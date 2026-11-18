  function duplicateRecordAuthors(card, authorSelector) {
    var nodes = cardOwnedNodes(card, authorSelector).filter(function(node) {
      return genericListAuthorMetadataNode(node) && !genericListInteractionOwner(node) && !duplicateRecordExcludedOwner(node, card) &&
        node.closest("article, li, tr") === card;
    });
    return nodes.filter(function(node) {
      return !nodes.some(function(other) { return other !== node && node.contains(other); });
    }).map(function(node) {
      var markdown = normalizeText(listTextWithReferences(node));
      if (!markdown) return null;
      var links = [];
      if (node.matches("a[href]")) links.push(node);
      Array.prototype.push.apply(links, Array.from(node.querySelectorAll("a[href]")));
      var destinations = links.map(function(link) {
        var url = materializedHttpUrl(link.getAttribute("href"));
        return url && listCanonicalKey(url);
      }).filter(Boolean).filter(function(value, index, values) {
        return values.indexOf(value) === index;
      }).sort();
      return {
        node: node,
        markdown: markdown,
        text: normalizeText(node.textContent).toLowerCase(),
        destinations: destinations.join("\u0000"),
        identity: markdown.toLowerCase() + "\u0000" + destinations.join("\u0000")
      };
    }).filter(Boolean).filter(function(author, index, authors) {
      return authors.findIndex(function(other) { return other.node === author.node; }) === index;
    });
  }

  function duplicateRecordTitleNodes(card) {
    var titles = Array.from(card.querySelectorAll(
      "h1, h2, h3, h4, h5, h6, [role='heading'], [itemprop~='headline'], [class*='title' i], [class*='headline' i]"
    )).filter(function(node) {
      if (node.closest("article, li, tr") !== card || listCardNodeHidden(node)) return false;
      if (node.matches("h1, h2, h3, h4, h5, h6, [role='heading'], [itemprop~='headline']")) return true;
      var hints = (node.getAttribute("class") || "").replace(/([a-z\d])([A-Z])/g, "$1 $2");
      var text = normalizeText(node.textContent);
      return /(?:^|[\s_-])(?:title|headline)(?:$|[\s_-])/i.test(hints) && text.length >= minimumListTitleLength(text);
    });
    return titles.filter(function(node) {
      return !titles.some(function(other) { return other !== node && node.contains(other); });
    });
  }

  function duplicateRecordExcludedOwner(node, recordCard) {
    if (listCardNodeHidden(node) || listExplicitAdvertisementOwner(node)) return true;
    var owner = node.closest("nav, header, footer, menu, form, [role='navigation'], [role='menu'], [role='toolbar']");
    if (!owner) return false;
    var role = (owner.getAttribute("role") || "").toLowerCase();
    return !(recordCard && recordCard.contains(owner) && owner.matches("header, footer") &&
      role !== "navigation" && role !== "menu" && role !== "toolbar" &&
      owner.closest("article, li, tr") === recordCard);
  }

  function duplicateRecordCandidate(card, authorSelector) {
    if (duplicateRecordExcludedOwner(card)) return null;
    if (card.parentElement && card.parentElement.closest("article, li, tr")) return null;

    var titleRecords = duplicateRecordTitleNodes(card).map(function(title) {
      var link = title.closest("a[href]") || title.querySelector("a[href]");
      if (!link || link.closest("article, li, tr") !== card || listCardNodeHidden(link)) return null;
      var url = materializedHttpUrl(link.getAttribute("href"));
      return { title: normalizeText(title.textContent).toLowerCase(), key: url && listCanonicalKey(url) };
    }).filter(function(record) { return record && record.title && record.key; });
    var primaryKeys = Array.from(new Set(titleRecords.map(function(record) {
      return record.key;
    }).filter(Boolean)));
    var titles = Array.from(new Set(titleRecords.map(function(record) {
      return record.title;
    }).filter(Boolean)));
    if (primaryKeys.length !== 1 || titles.length !== 1) return null;

    var primaryKey = primaryKeys[0];
    var competing = cardOwnedNodes(card, "a[href]").some(function(link) {
      var authorOwner = link.closest(authorSelector);
      if ((authorOwner && card.contains(authorOwner) && genericListAuthorMetadataNode(authorOwner)) || genericListInteractionOwner(link)) return false;
      var url = materializedHttpUrl(link.getAttribute("href"));
      return url && listCanonicalKey(url) !== primaryKey;
    });
    return {
      card: card,
      key: primaryKey,
      title: titles[0],
      authors: duplicateRecordAuthors(card, authorSelector),
      competing: competing
    };
  }

  function duplicateRecordAuthorMarkdown(authors) {
    var texts = Array.from(new Set(authors.map(function(author) { return author.text; }).filter(Boolean)));
    if (texts.length !== 1) return "";
    var linked = authors.filter(function(author) { return author.destinations; });
    var destinations = Array.from(new Set(linked.map(function(author) { return author.destinations; })));
    if (destinations.length > 1) return "";
    return (linked[0] || authors[0] || {}).markdown || "";
  }

  function duplicateRecordSimpleBylineContext(item, represented, items) {
    var card = represented.card;
    var headline = represented.item.sourceNode;
    var byline = item.sourceNode;
    var field = represented.field;
    if (!headline.matches("a[href]") || !card.contains(headline) || !field.contains(byline) ||
        normalizeText(item.text || "") !== normalizeText(byline.textContent || "") ||
        (item.displayText && normalizeText(item.displayText) !== normalizeText(item.text || ""))) return false;
    var extraFields = ["category", "contextHeading", "author", "time", "score", "replyCount",
      "community", "image", "caption", "contentCard", "supplementalCard", "sourceOwnedLegacyPeerContext",
      "tableCells", "tableRowDetail", "tableReferenceDetail"];
    if (extraFields.some(function(name) { return !!item[name]; })) return false;
    if (item.summary && item.summary !== represented.item.author) return false;
    var authorText = normalizeText(field.textContent || "");
    var detail = normalizeText(item.detail || "");
    if (detail && authorText.indexOf(detail) === -1) return false;

    var anchors = Array.from(card.querySelectorAll("a[href]"));
    if (anchors.filter(function(anchor) { return field.contains(anchor); }).length !== 1) return false;
    var primaryUrl = materializedHttpUrl(headline.getAttribute("href"));
    if (!primaryUrl) return false;
    var thumbnails = anchors.filter(function(anchor) { return anchor !== headline && anchor !== byline; });
    if (thumbnails.some(function(anchor) {
      var url = materializedHttpUrl(anchor.getAttribute("href"));
      return !url || listCanonicalKey(url) !== listCanonicalKey(primaryUrl) ||
        anchor.childNodes.length || anchor.hasAttribute("id") || anchor.hasAttribute("name") ||
        anchor.hasAttribute("aria-label");
    })) return false;
    if (card.querySelector("[id], [name]") &&
        Array.from(card.querySelectorAll("[id], [name]")).some(function(node) {
          return node !== headline && node !== byline;
        })) return false;

    var originalNodes = Array.from(card.querySelectorAll("*"));
    var consumed = new Set([headline, field].concat(thumbnails));
    var clone = card.cloneNode(true);
    // Preserve source/clone positions until visibility pruning has completed.
    pruneListCardVisibility(card, clone);
    var clonedNodes = Array.from(clone.querySelectorAll("*"));
    var visibleNodes = originalNodes.filter(function(node) {
      return !listCardNodeHidden(node);
    });
    if (visibleNodes.length !== clonedNodes.length || visibleNodes.some(function(node, index) {
      return node.tagName !== clonedNodes[index].tagName;
    })) return false;
    visibleNodes.forEach(function(node, index) {
      if (consumed.has(node)) clonedNodes[index].remove();
    });
    if (normalizeText(clone.textContent || "") ||
        clone.querySelector("*:not(div):not(span):not(p):not(br)")) return false;
    var unselected = thumbnails.filter(function(anchor) {
      return !items.some(function(other) { return other.sourceNode === anchor; });
    });
    if (unselected.length) {
      represented.item.sourceOwnedBylineThumbnailLinks = Array.from(new Set(
        (represented.item.sourceOwnedBylineThumbnailLinks || []).concat(unselected)
      ));
    }
    return true;
  }

  function mergeDuplicateRecordAuthorContext(root, items) {
    if (!root || !root.querySelectorAll || !items || !items.length) return;
    var authorSelector = "[rel~='author'], [itemprop~='author'], [data-author], [class*='author' i], [class*='byline' i]";
    var candidatesByUrl = {};
    var representedAuthors = [];

    Array.prototype.forEach.call(root.querySelectorAll("article, li, tr"), function(card) {
      var candidate = duplicateRecordCandidate(card, authorSelector);
      if (!candidate) return;
      if (!candidatesByUrl[candidate.key]) candidatesByUrl[candidate.key] = [];
      candidatesByUrl[candidate.key].push(candidate);
    });

    items.forEach(function(item) {
      var key = item && item.url && listCanonicalKey(item.url);
      var recordCard = item && item.sourceNode && item.sourceNode.closest && item.sourceNode.closest("article, li, tr");
      if (!key || !item.sourceNode || duplicateRecordExcludedOwner(item.sourceNode, recordCard) ||
          !candidatesByUrl[key]) return;
      var candidates = candidatesByUrl[key].filter(function(candidate) {
        if (!candidate.card.contains(item.sourceNode)) return true;
        return item.sourceNode.closest && item.sourceNode.closest("article, li, tr") === candidate.card;
      });
      var title = normalizeText(item.text || "").toLowerCase();
      var matching = candidates.filter(function(candidate) { return candidate.title === title; });
      if (!matching.length || matching.some(function(candidate) { return candidate.competing; })) return;
      var physicalAuthors = matching.reduce(function(values, candidate) {
        return values.concat(candidate.authors);
      }, []);
      var authors = physicalAuthors.filter(function(author, index, values) {
        return values.findIndex(function(other) { return other.identity === author.identity; }) === index;
      });
      var author = duplicateRecordAuthorMarkdown(authors);
      if (!author) return;
      if (!item.author) item.author = author;
      if (item.author !== author || item.sourceOrderedHomepageArticle || item.sourceOrderedLegacyTableRecord ||
          item.sourceOrderedRepeatedRecord || item.sourceOrderedHeadingCard || item.sourceOrderedStructuredCard) return;
      matching.forEach(function(candidate) {
        if (candidate.card !== recordCard || !candidate.card.contains(item.sourceNode) || candidate.authors.length !== 1) return;
        var field = candidate.authors[0];
        if (field.markdown !== author || field.node.contains(item.sourceNode)) return;
        representedAuthors.push({ item: item, card: candidate.card, field: field.node });
      });
    });
    if (!representedAuthors.length) return;
    var retained = items.filter(function(item) {
      return !representedAuthors.some(function(represented) {
        return item !== represented.item && item.groupLabel == null &&
          !item.sourceOrderedHomepageArticle && !item.sourceOrderedLegacyTableRecord &&
          !item.sourceOrderedRepeatedRecord && !item.sourceOrderedHeadingCard && !item.sourceOrderedStructuredCard &&
          item.sourceNode && item.sourceNode.matches("a[href]") && item.card === represented.card &&
          item.sourceNode.closest("article, li, tr") === represented.card &&
          represented.field.contains(item.sourceNode) && duplicateRecordSimpleBylineContext(item, represented, items);
      });
    });
    for (var index = 0; index < items.length;) {
      if (retained.indexOf(items[index]) === -1) items.splice(index, 1);
      else index += 1;
    }
  }
