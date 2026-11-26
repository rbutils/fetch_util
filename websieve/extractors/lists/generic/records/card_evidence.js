  function applyRepeatedRecordIdentity(candidate, record) {
    if (!record) return;
    candidate.repeatedRecordIdentity = record.identity;
    candidate.dedupeKey = record.identity;
  }

  function repeatedRecordOwnsHeadlineCard(candidate, record) {
    var card = candidate.card;
    var link = candidate.sourceNode;
    if (!record || !card || card !== record.node || !card.matches("article, div, section, a[href]") ||
        !link || !card.contains(link)) return false;
    var headings = Array.prototype.filter.call(card.querySelectorAll("h1, h2, h3, h4, h5, h6"), function(heading) {
      return heading.contains(link) || link.contains(heading);
    });
    return headings.length === 1;
  }

  function pushUniqueListCandidate(candidates, seen, candidate) {
    if (!candidate) return false;

    applyLinkedHeadingRecordIdentity(candidate);
    var canonicalKey = candidate.canonicalKey || listCanonicalKey(candidate.url);
    var dedupeKey = candidate.dedupeKey || canonicalKey;
    if (dedupeKey && dedupeKey.nodeType === 1) {
      if (!Object.prototype.hasOwnProperty.call(seen, "__fetchUtilPhysicalRecordNodes")) {
        Object.defineProperty(seen, "__fetchUtilPhysicalRecordNodes", { value: new WeakSet() });
      }
      if (seen.__fetchUtilPhysicalRecordNodes.has(dedupeKey)) return false;
      seen.__fetchUtilPhysicalRecordNodes.add(dedupeKey);
      seen["url:" + canonicalKey] = true;
    } else {
      var key = candidate.text + "|" + dedupeKey;
      if (seen[key] || seen["url:" + dedupeKey]) return false;
      seen[key] = true;
      seen["url:" + dedupeKey] = true;
    }
    candidate.canonicalKey = canonicalKey;
    candidates.push(candidate);
    return true;
  }

  function listItemsQualityScore(items) {
    return (items || []).reduce(function(total, item, index) {
      var value = Math.max(0, item && item.rankScore ? item.rankScore : textLength(item && item.text));
      value = Math.min(value, 1200);
      if (index >= 8) value = Math.round(value / 2);
      return total + value;
    }, 0);
  }

  function collectCardLinkCandidates(root, options) {
    options = options || {};
    root = root || document;

    var cards = [];
    var selectors = options.cardSelectors || [];
    var seenCards = [];
    var seenCandidates = {};
    var items = [];
    var minTitleLength = options.minTitleLength || 0;
    var maxTitleLength = options.maxTitleLength || Infinity;
    var dedupe = options.dedupe !== false;

    if (typeof selectors === "string") selectors = [selectors];

    function pushCard(node) {
      if (!node || elementVisuallyHidden(node) || seenCards.indexOf(node) !== -1) return;
      seenCards.push(node);
      cards.push(node);
    }

    function candidateKeys(candidate, card, link) {
      var keys;
      if (options.keyBuilder) keys = options.keyBuilder(candidate, card, link);
      if (keys === null || keys === undefined) keys = [candidate.text + "|" + (candidate.url || "")];
      if (!Array.isArray(keys)) keys = [keys];
      return keys.filter(Boolean);
    }

    selectors.forEach(function(selector) {
      Array.prototype.forEach.call(root.querySelectorAll(selector), pushCard);
    });
    if (!selectors.length && root.querySelectorAll) pushCard(root);

    cards.forEach(function(card) {
      var link = options.linkBuilder ? options.linkBuilder(card) : (options.linkSelector ? card.querySelector(options.linkSelector) : null);
      var candidate = options.candidateBuilder ? options.candidateBuilder(card, link) : null;
      var keys;
      if (!candidate) return;
      candidate.text = normalizeText(candidate.text || "");
      candidate.url = candidate.url || "";
      var candidateMinTitleLength = typeof minTitleLength === "function" ? minTitleLength(candidate.text) : minTitleLength;
      if (!candidate.text || candidate.text.length < candidateMinTitleLength || candidate.text.length > maxTitleLength) return;
      if (!options.allowMissingUrl && !candidate.url) return;
      if (options.rejectCandidate && options.rejectCandidate(candidate, card, link)) return;
      if (candidate.detail === undefined && options.detailBuilder) candidate.detail = options.detailBuilder(card, candidate, link);

      keys = candidateKeys(candidate, card, link);
      if (dedupe && keys.some(function(key) { return seenCandidates[key]; })) return;
      if (dedupe) keys.forEach(function(key) { seenCandidates[key] = true; });
      items.push(candidate);
    });

    return items;
  }

  function cardOwnedNodes(card, selector) {
    var nodes = Array.prototype.filter.call(card.querySelectorAll(selector), function(node) { return !listCardNodeHidden(node); });
    if (card.matches && card.matches("tr")) return nodes;
    var boundary = genericListFieldBoundary(card);
    return nodes.filter(function(node) {
      if (genericListRecordMetadataOwner(node) === card) return true;
      if (boundary) return closestGenericListFieldCard(node) === card;
      var owner = node.closest(genericListCardSelector());
      while (owner && owner !== card && card.contains(owner)) {
        if (genericListFieldBoundary(owner)) return false;
        owner = owner.parentElement && owner.parentElement.closest(genericListCardSelector());
      }
      return true;
    });
  }

  function sectionCardCandidate(card, options) {
    var context = options && options.listContext || listPageContext();
    if (options && options.directCard) {
      var directLink = card.matches && card.matches("a[href]") ? card : card.querySelector("a[href]");
      var directText = normalizeText((card.querySelector("h1, h2, h3, h4") || directLink || {}).textContent || "");
      if (directLink && directText.length >= 6) {
        var directHref = directLink.getAttribute("href") || "";
        var directUrl = materializedHttpUrl(directHref);
        var directCandidate = { text: directText, url: directUrl, detail: "", rankScore: directText.length };
        directCandidate.canonicalKey = directUrl ? listCanonicalKey(directUrl) : "unlinked:" + directText.toLowerCase() + "|href:" + directHref;
        directCandidate.card = card;
        directCandidate.sourceNode = directLink;
        addCardContext(directCandidate, card);
        return directCandidate;
      }
    }
    var nestedCards = card.querySelectorAll(genericListCardSelector());
    if (Array.prototype.some.call(nestedCards, function(nested) {
      return genericListNestedCard(nested) && genericListNestedCardReplaces(card, nested);
    })) return null;
    var links = cardOwnedNodes(card, "a[href]").filter(function(anchor) {
      return !anchor.matches("[rel='author'], [itemprop='author']") &&
        !anchor.closest("[class*='author' i], [class*='byline' i]");
    });
    var headingLink = links.filter(function(anchor) {
      return !!(anchor.closest("h1, h2, h3, h4") || anchor.querySelector("h1, h2, h3, h4"));
    })[0];
    if (card.matches && card.matches("a[href]")) links = [card];
    var namedCard = card.matches && (card.matches("tr") ||
      (card.matches(".post, .entry") && genericListCardBoundary(card)) ||
      genericListDirectAnchorCard(card, card.parentElement));
    if (!headingLink && !namedCard && !cardOwnedNodes(card, "p, [class*='summary'], [class*='description'], [class*='excerpt'], time, img[alt]:not([alt=''])").length) return null;
    var link = headingLink;
    if (!link) {
      var bestScore;
      link = links.reduce(function(best, anchor) {
        var candidate = listLinkCandidate(anchor, card, context, true);
        if (candidate && (!best || candidate.rankScore > bestScore)) {
          bestScore = candidate.rankScore;
          return anchor;
        }
        return best;
      }, null);
    }
    if (!link && options && options.ancestorLink) link = card.closest("a[href]");
    var candidate = listLinkCandidate(link, card, context, true);
    if (!candidate && link) {
      var href = link.getAttribute("href");
      var text = normalizeText(link.textContent || link.getAttribute("aria-label") || "");
      var url = materializedHttpUrl(href);
      if (linkedNarrativeRouteKind(url ? new URL(url).pathname : href) === "action") return null;
      if (href && url && text.length >= 6 && text.length <= 220) candidate = { text: text, url: url, detail: "", rankScore: text.length };
    }
    if (!candidate) return null;

    if (!context.anchorIndices) {
      context.anchorIndices = new WeakMap();
      document.querySelectorAll("a[href]").forEach(function(anchor, index) { context.anchorIndices.set(anchor, index); });
    }
    candidate.domIndex = context.anchorIndices.has(link) ? context.anchorIndices.get(link) : -1;
    if (candidate.url) {
      candidate.canonicalKey = listCanonicalKey(candidate.url);
    }
    candidate.card = listCardRoot(link, card, genericListLinkGroup(link, context.linkGroups), context.figureCollections);
    candidate.sourceNode = link;
    addCardContext(candidate, candidate.card);
    return candidate;
  }

  function completeCardText(card, selectors) {
    var field = cardOwnedNodes(card, selectors)[0];
    if (!field) return "";
    return listTextWithReferences(field);
  }

  function meaningfulMediaText(card) {
    var media = cardOwnedNodes(card, "img[alt]:not([alt='']), figcaption")[0];
    if (!media) return "";

    var text = normalizeText(media.getAttribute ? media.getAttribute("alt") : media.textContent);
    if (text.length <= 2 || /^(image|photo|thumbnail|logo|icon|avatar)$/i.test(text)) return "";
    return text;
  }

  function listTableCellText(cell) {
    var text = normalizeText(cell.innerText || cell.textContent || "");
    if (text) return text;

    var labels = [];
    var nodes = [cell].concat(Array.prototype.slice.call(cell.querySelectorAll("[aria-label], [title], img[alt]")));
    nodes.forEach(function(node) {
      var label = normalizeText(node.getAttribute("aria-label") || node.getAttribute("title") || node.getAttribute("alt") || "");
      if (label && labels.indexOf(label) === -1) labels.push(label);
    });
    return labels.join(" ");
  }

  function listTableCellReferences(cell, title, primaryUrl, titleCell) {
    var links = Array.prototype.slice.call(cell.querySelectorAll("a[href]"));
    if (!links.some(function(link) {
      var url = materializedHttpUrl(link.getAttribute("href"));
      var label = listTableCellText(link);
      return url && label && (!titleCell || url !== primaryUrl || label !== title);
    })) return null;

    var clone = cell.cloneNode(true);
    var references = Array.prototype.map.call(clone.querySelectorAll("a[href]"), function(link) {
      var slot = clone.ownerDocument.createTextNode("");
      link.replaceWith(slot);
      return { slot: slot, link: link };
    });
    if (!normalizeText(clone.textContent)) return null;

    references.forEach(function(reference) {
      var link = reference.link;
      var label = listTableCellText(link);
      var url = materializedHttpUrl(link.getAttribute("href"));
      reference.slot.textContent = !label || (titleCell && label === title && url === primaryUrl) ? "" : markdownLink(label, url);
    });
    return normalizeText(clone.textContent);
  }

  function listTableRowDetail(row, title, logicalCells, references, readHeaders) {
    var cells = logicalCells || tableIndexCells(row);
    var cellsAreLogical = !!logicalCells;
    var table = row.closest && row.closest("table");
    var headers = table ? (readHeaders || tableIndexHeaders)(table) : [];
    var titleCellIndex = cells.findIndex(function(cell) {
      return cell && listTableCellText(cell).indexOf(title) !== -1;
    });
    var headerIndex = 0;
    return cells.map(function(cell, index) {
      if (!cell) return "";
      if (cellsAreLogical && index > 0 && cells[index - 1] === cell) return "";
      var label = headers[cellsAreLogical ? index : headerIndex] || "";
      if (!cellsAreLogical) headerIndex += tableIndexSpan(cell, "colSpan", "colspan");
      var value = listTableCellText(cell);
      if (genericListControlText(label) || genericListControlMetadataText(value)) return "";
      var titleIndex = value.indexOf(title);
      if (titleIndex !== -1) value = normalizeText(value.slice(0, titleIndex) + " " + value.slice(titleIndex + title.length));
      if (!value) return "";
      // Format references after title removal so a title cannot alter a destination URL.
      if (references) value = listTableCellReferences(cell, title, references.url, index === titleCellIndex) || value;

      return index !== titleCellIndex && label && label.toLowerCase() !== value.toLowerCase() ? label + ": " + value : value;
    }).filter(Boolean).join(" | ");
  }

  function addCardContext(candidate, card) {
    var contextHeading = genericListCardContextHeading(card, candidate.sourceNode);
    var existingHeadings = candidate.titleHeadings || [];
    if (contextHeading && !existingHeadings.some(function(heading) {
      return heading === contextHeading.node ||
        normalizeText(heading.textContent || "") === contextHeading.text;
    })) {
      candidate.contextHeading = contextHeading.text;
      candidate.contextHeadingNode = contextHeading.node;
    }
    candidate.summary = completeCardText(card, "[class*='summary'], [class*='description'], [class*='excerpt'], p");
    candidate.category = completeCardText(card, "[class*='category'], [class*='eyebrow'], [class*='kicker']");

    var time = cardOwnedNodes(card, "time")[0];
    if (time) candidate.time = normalizeText(time.getAttribute("datetime") || time.textContent);

    candidate.image = meaningfulMediaText(card);
    if (normalizeText(candidate.image) === normalizeText(candidate.text)) candidate.image = "";
    candidate.caption = completeCardText(card, "figcaption");
  }
