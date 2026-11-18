  function listElementHidden(node) {
    return elementSubtreeHidden(node);
  }

  function visibleListClone(node, preservedRoots, elementMap, portalRoot) {
    if (!node || listElementHidden(node)) return document.createElement("div");
    var clone = safeDeepClone(node, document);
    if (node.matches && node.matches("table")) tableIndexAnnotateClone(node, clone);
    var eventSources = listImageCollectionEventSources(node);
    var informationAsides = !!(node.querySelector && node.querySelector("aside")) && homepageRootPath();
    var featuredAsides = informationAsides && portalRoot;
    var mapElements = !!elementMap || eventSources.length > 0 || !!informationAsides;
    var sourceToVisible = mapElements ? new Map() : null;
    var visibleToCleaned = mapElements ? new Map() : null;
    pruneHiddenClone(node, clone, preservedRoots, null, false, sourceToVisible);
    var visibleToSource = featuredAsides ? new Map() : null;
    if (visibleToSource) sourceToVisible.forEach(function(visible, source) {
      visibleToSource.set(visible, source);
    });
    if (informationAsides) preserveHomepageInformationAsides(node, clone, sourceToVisible);
    unwrapListOwnedHeaders(clone);
    preserveHomepageListAsides(clone);
    var featuredResources = [];
    if (featuredAsides) {
      featuredResources = preserveHomepageFeaturedResources(node, clone, sourceToVisible, visibleToSource);
      featuredResources = featuredResources.concat(
        preserveHomepageLinkedImageCollections(node, clone, sourceToVisible, visibleToSource)
      );
    }
    var cleaned = cleanDisposableClone(clone, "[data-fetchutil-editorial-aside], [data-fetchutil-homepage-information]", visibleToCleaned);
    featuredResources.forEach(function(entry) {
      entry.placeholder = visibleToCleaned.get(entry.placeholder);
      entry.fields = entry.fields.map(function(field) { return visibleToCleaned.get(field); });
    });
    if (elementMap && featuredResources.length) elementMap.featuredResources = featuredResources;
    if (eventSources.length) preserveListImageCollectionEvents(eventSources, sourceToVisible, visibleToCleaned, cleaned);
    if (elementMap) {
      sourceToVisible.forEach(function(visibleNode, sourceNode) {
        var cleanedNode = visibleToCleaned.get(visibleNode);
        if (cleanedNode && (cleanedNode === cleaned || cleaned.contains(cleanedNode))) {
          elementMap.set(sourceNode, cleanedNode);
        }
      });
    }
    return cleaned;
  }

  function extractListItems(root, options) {
    var structuredCardTitleLinks = preserveStructuredCardLinks(root);
    var itemSelector = [
      genericListAnchorCardSelector(),
      "tr.athing", "tr[data-id][data-url*='/remote-jobs/']", "article", "li", "section",
      ".item", ".story", ".post", ".entry", ".news", ".headline", ".feed-item",
      "[class*='card' i]", "a[href][class*='item' i]", "[class*='result' i]", "[class*='teaser' i]", "[class*='news' i]",
      "[class*='headline' i]", "[class*='feed' i]", "[class*='thread' i]", "[class*='topic-list' i]",
      "[class*='job-card' i]", "[data-testid='slider_container']", "[data-test='jobListing']",
      "[data-jobid]", "[data-url*='/remote-jobs/']", ".structItem", ".discussionListItem"
    ].join(", ");
    var itemNodes = Array.prototype.slice.call(root.querySelectorAll(itemSelector));
    var seen = {};
    var candidates = [];
    var sourceNodes = new Map();
    var acceptedLinks = new Set();
    var context = listPageContext();
    context.fallbackCardText = context.cardText;
    context.producerProvenCardTitles = options && options.producerProvenCardTitles;
    context.structuredCardTitleLinks = structuredCardTitleLinks;
    var repeatedRecordByLink = new Map();
    (options && options.repeatedRecordCollection && options.repeatedRecordCollection.records || []).forEach(function(record) {
      if (!record.node || !record.node.querySelectorAll) return;
      var links = Array.from(record.node.querySelectorAll("a[href]"));
      if (record.node.matches && record.node.matches("a[href]")) links.unshift(record.node);
      links.forEach(function(link) {
        if (listCanonicalKey(materializedHttpUrl(link.getAttribute("href")) || "") !== record.destination) return;
        repeatedRecordByLink.set(link, repeatedRecordByLink.has(link) ? null : record);
      });
    });
    var tableIndexSource = linkedTableIndexRoot();
    context.tableIndexPage = !!tableIndexSource;
    var pageIdentity = [location.pathname, document.title, (document.querySelector("h1") || {}).textContent].join(" ");
    var caseRecordContext = /\b(?:cases?|defendants?|records?|dockets?|matters?)\b/i.test(pageIdentity);

    function looksLikeMetaLink(text, href, container, directAnchorCard, link, narrativeRoute) {
      var tableRow = context.tableIndexPage && container && container.matches && container.matches("tr");
      var chromeOwnedCard = !!(link && container && container.parentElement &&
        container.parentElement.__fetchUtilChromeOwnedListRecords && genericListStructuredCardLink(container) === link);
      var identity = materializedHttpUrl(href);
      var provenRecord = identity && repeatedRecordByLink.get(link);
      var anchorMinimum = provenRecord ? 1 : minimumListTitleLength(text);
      if (link && genericListImageTitleCard(link)) anchorMinimum = 1;
      else if (directAnchorCard && genericListWrappedAnchorCard(link)) anchorMinimum = Math.min(6, anchorMinimum);
      var producerProvenTitle = link && context.producerProvenCardTitles && context.producerProvenCardTitles.has(link);
      var minimumLength = producerProvenTitle ? 1 :
        (tableRow ? 2 : (directAnchorCard || chromeOwnedCard || provenRecord ? anchorMinimum : (caseRecordContext ? 3 : 18)));
      if (link && genericListLinkGroup(link, context.linkGroups)) minimumLength = 1;
      if (link && genericListNumberedCollectionLink(link, context.numberedCollections)) minimumLength = 1;
      return text.length < minimumLength ||
        genericListControlText(text) ||
        /^[\w.-]+\.[a-z]{2,}$/i.test(text) ||
        /(?:^|[?&])(user|from|site|goto)=/i.test(href) ||
        looksLikeFooterLink(text, narrativeRoute ? "" : href) ||
        listNoiseText(text);
    }

    function pushLink(link, container) {
      if (acceptedLinks.has(link)) return;
      var candidate = listLinkCandidate(link, container, context, true);
      var href = candidate && (candidate.url || (link && link.getAttribute("href")) || "");
      var directAnchorCard = genericListDirectAnchorCard(link, container) ||
        !!(candidate && (genericListPairedMediaCard(link) === candidate.card || genericListImageTitleCard(link) === candidate.card));
      if (!candidate || looksLikeMetaLink(candidate.text, href, container, directAnchorCard, link,
          candidate.sourceOwnedNarrativeRoute)) return;
      candidate.sourceNode = link;
      addCardContext(candidate, candidate.card);
      var repeatedRecord = repeatedRecordByLink.get(link);
      if (repeatedRecord) {
        applyRepeatedRecordIdentity(candidate, repeatedRecord);
        candidate.text = repeatedRecord.title;
        candidate.rankScore = candidate.text.length + normalizeText(candidate.detail || "").length;
        if (repeatedRecord.mediaMarkdown.length) candidate.image = repeatedRecord.mediaMarkdown.join(" ");
        if (repeatedRecordOwnsHeadlineCard(candidate, repeatedRecord)) candidate.sourceOrderedRepeatedRecord = true;
      }
      if (pushUniqueListCandidate(candidates, seen, candidate)) {
        sourceNodes.set(candidate, link);
        acceptedLinks.add(link);
      }
    }

    function bestLink(node) {
      if (node.matches("a[href]")) return genericListCardBoundary(node) ? node : null;
      var headingLink = node.querySelector("h1 a[href], h2 a[href], h3 a[href], h4 a[href], a[href] h1, a[href] h2, a[href] h3, a[href] h4");
      if (headingLink) return headingLink.closest("a[href]") || headingLink;

      var links = Array.prototype.slice.call(node.querySelectorAll("a[href]"));
      links = links.filter(function(link) {
        var text = normalizeText(link.textContent || link.getAttribute("aria-label") || "");
        return text &&
          !looksLikeFooterLink(text, link.getAttribute("href") || "") &&
          !listChromeNode(link) &&
          !listChromeNode(link.parentElement) &&
          !listChromeAncestor(link);
      });
      links.sort(function(a, b) {
        var aSafe = !!materializedHttpUrl(a.getAttribute("href"));
        var bSafe = !!materializedHttpUrl(b.getAttribute("href"));
        if (aSafe !== bSafe) return bSafe - aSafe;
        var aText = normalizeText(a.textContent || a.getAttribute("aria-label") || "");
        var bText = normalizeText(b.textContent || b.getAttribute("aria-label") || "");
        return bText.length - aText.length;
      });
      return links[0] || null;
    }

    if (context.tableIndexPage && root.matches && root.matches("table")) {
      var primaryColumn = tableIndexPrimaryColumn(tableIndexSource);
      var dataRows = tableIndexMappedDataRows(tableIndexSource, root) || tableIndexDataRows(root);
      tableIndexClearCloneAnnotations(root);
      dataRows.forEach(function(dataRow) {
        var row = dataRow.row;
        var primary = tableIndexPrimaryLink(row, dataRow.cells, 2, primaryColumn, true);
        if (!primary) return;

        var text = normalizeText(primary.link.textContent || primary.link.getAttribute("aria-label") || "");
        var detail = stripGenericListControlPhrases(listTableRowDetail(row, text, dataRow.cells, null, context.readTableHeaders));
        var candidate = {
          text: text,
          url: primary.url,
          detail: detail,
          rankScore: text.length + detail.length,
          card: row,
          tableCells: dataRow.cells,
          canonicalKey: primary.url || "unlinked:" + text.toLowerCase() + "|href:" + primary.href,
          dedupeKey: (primary.url || "unlinked:" + text.toLowerCase() + "|href:" + primary.href) + "|row:" + normalizeText(detail).toLowerCase()
        };
        pushUniqueListCandidate(candidates, seen, candidate);
      });
      return candidates;
    }

    var dataTables = structuredListTables(root);
    context.coveredRecordTables = dataTables;
    dataTables.forEach(function(table) {
      structuredListTableItems(table).forEach(function(candidate) {
        if (pushUniqueListCandidate(candidates, seen, candidate)) sourceNodes.set(candidate, candidate.card);
      });
      table.querySelectorAll("a[href]").forEach(function(link) { acceptedLinks.add(link); });
    });
    itemNodes.forEach(function(node) {
      if (dataTables.some(function(table) { return table.contains(node); })) return;
      if (!node.matches("tr") && node.querySelectorAll("tr a[href]").length >= 2) return;
      pushLink(bestLink(node), node);
    });

    // Recognizing one collection must not disable discovery of the other records.
    var anchors = Array.prototype.filter.call(root.querySelectorAll("a[href]"), function(link) {
      if (acceptedLinks.has(link)) return false;
      var text = normalizeText(link.textContent);
      var href = link.getAttribute("href");
      if (!href || href[0] === "#") return false;
      var tableRow = context.tableIndexPage && link.closest("tr");
      if (looksLikeMetaLink(text, href, tableRow, false, link)) return false;
      return text.length <= 220;
    });
    anchors.forEach(function(link) {
      var container = link.closest("tr, li, article, figure, section, div") || link.parentElement;
      pushLink(link, container);
    });
    extractFallbackHeadlineItems(root, context, repeatedRecordByLink).forEach(function(candidate) {
      if (acceptedLinks.has(candidate.sourceNode)) return;
      if (candidate.sourceNode && dataTables.some(function(table) { return table.contains(candidate.sourceNode); })) return;
      if (pushUniqueListCandidate(candidates, seen, candidate)) sourceNodes.set(candidate, candidate.sourceNode);
    });
    candidates.sort(function(a, b) {
      var position = sourceNodes.get(a).compareDocumentPosition(sourceNodes.get(b));
      return position & Node.DOCUMENT_POSITION_FOLLOWING ? -1 : position & Node.DOCUMENT_POSITION_PRECEDING ? 1 : 0;
    });

    // A mixed root still needs the full alternative inventory for selection.
    var allRecordsTableOwned = candidates.length > 0 && candidates.every(function(candidate) {
      return candidate.card && dataTables.some(function(table) { return table.contains(candidate.card); });
    });
    Object.defineProperty(candidates, "__fetchUtilSupportingLinks", { value: context.supportingLinks });
    Object.defineProperty(candidates, "__fetchUtilFallbackContext", { value: {
      supportingLinks: context.supportingLinks,
      coveredRecordTables: allRecordsTableOwned ? dataTables : [],
      fallbackCardText: context.fallbackCardText
    } });
    Object.defineProperty(candidates, "__fetchUtilRepeatedRecordByLink", { value: repeatedRecordByLink });
    return candidates;
  }

  function listDescriptionOwnerCard(item) {
    var card = item && item.card;
    var itemUrl = materializedHttpUrl(item && item.url);
    if (!card || !itemUrl) return null;
    var primary = genericListStructuredCardLink(card);
    if (!primary || listCanonicalKey(materializedHttpUrl(primary.getAttribute("href")) || "") !== listCanonicalKey(itemUrl)) {
      return null;
    }
    if (item.contentCard) return item.contentCard;
    var headingUrls = {};
    cardOwnedNodes(card, "h1 a[href], h2 a[href], h3 a[href], h4 a[href]").forEach(function(link) {
      if (elementSubtreeHidden(link)) return;
      var url = materializedHttpUrl(link.getAttribute("href"));
      if (url) headingUrls[listCanonicalKey(url)] = true;
    });
    if (Object.keys(headingUrls).length !== 1) return null;
    var proseCount = cardOwnedNodes(card, "p").filter(function(paragraph) {
      return !elementSubtreeHidden(paragraph) && normalizeText(paragraph.textContent || "").length >= 24;
    }).length;
    if (!card.matches("article, [class~='story' i], [itemtype*='Article']") && proseCount < 2) return null;
    return card;
  }

  function listDescriptionItemValues(item, primaryUrls, primaryRecordKeys, readTableHeaders) {
    if (!item) return [];
    var values = [item.text].concat(listItemContextValues(item, primaryUrls, primaryRecordKeys, readTableHeaders));
    var ownerCard = listDescriptionOwnerCard(item);
    if (ownerCard) {
      var rendered = values.join("\n");
      cardOwnedNodes(ownerCard, "p, blockquote").forEach(function(block) {
        if (elementSubtreeHidden(block)) return;
        var expected = listTextWithReferences(block, false, item.url);
        if (expected && rendered.indexOf(expected) >= 0) values.push(block.textContent || "");
      });
    }
    return values.map(normalizeText).filter(Boolean);
  }

  function listDescriptionDuplicateCard(node, items) {
    var card = closestGenericListCard(node);
    if (!card || items.some(function(item) { return item && item.card === card; })) return null;

    var retained = new Set(items.map(function(item) {
      if (item && item.url) return listCanonicalKey(item.url);
      return item && item.canonicalKey;
    }).filter(Boolean));
    var duplicate = cardOwnedNodes(card, "a[href]").some(function(link) {
      var url = materializedHttpUrl(link.getAttribute("href"));
      return url && retained.has(listCanonicalKey(url));
    });
    return duplicate ? card : null;
  }

  function listDescriptionRecordClass(node) {
    return Array.prototype.some.call(node.classList || [], function(className) {
      return /(?:^|[-_])(?:card|story|teaser|item|result|news|post|entry)(?:$|[-_])/i.test(className) ||
        /(?:Card|Story|Teaser|Item|Result|News)(?:$|[A-Z])/.test(className);
    });
  }

  function listDescriptionReferencesRepresented(node, values, primaryReferences, primaryUrls) {
    return Array.prototype.every.call(node.querySelectorAll("a[href]"), function(link) {
      if (listCardNodeHidden(link)) return true;
      var url = materializedHttpUrl(link.getAttribute("href"));
      if (!url) return true;
      if (primaryReferences && primaryReferences.has(url)) return true;
      if (primaryUrls && primaryUrls.has(listCanonicalKey(url))) return true;
      return values.some(function(value) { return value.indexOf(url) >= 0; });
    });
  }
