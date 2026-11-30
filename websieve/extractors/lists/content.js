  function renderSelectedListContent(best) {
    if (!best.sectionCount) {
      var descriptions = listDescriptionParts(best.root, best.items, {
        preserveUnrepresentedText: true,
        includeDisclosureLabels: true,
        sourceOwnedDescriptionNodes: best.sourceOwnedDescriptionNodes,
        sourceOwnedResultCountNodes: best.sourceOwnedResultCountNodeSet
      });
      descriptions = descriptions.concat(sourceOwnedResultStatusDescriptionParts(best.sourceOwnedResultStatusNodes, best.root));
      best.descText = descriptions.map(function(part) { return part.markdown; }).join("\n\n");
      best.renderedSections = {
        regions: [{ node: best.root, label: "", cards: best.items }]
      };
      best.renderedDescriptions = descriptions;
      best.markdown = sectionedListMarkdownWithDescriptions(best.renderedSections, descriptions) || listMarkdown(best.items);
    }
    applyListTableMarkdown(best);
    if (best.items.length >= 2 && best.items.every(function(item) { return item.sourceOrderedStructuredCard; })) {
      best.markdown = markdownFor(best.root.innerHTML);
    }
    applyListSourceTableContext(best);
    preserveListBodyImageMarkdown(best);
    if (!best.sourceTableMarkdown && best.sourceClones &&
        readabilitySectionResourceCardGroups(best.root, best.sourceClones).size) {
      best.sourceBodyMarkdown = markdownFor(listBodyMarkdownHtml(best.root), false, false, true, convertListBodyMarkdown);
      best.markdown = best.sourceBodyMarkdown;
    }
    applyListFooterDataMarkdown(best);
  }

  function preserveDirectTableHeading(result, best) {
    var table = best.sourceNode;
    if (!table || !table.isConnected || !table.matches("table") || table.parentElement !== document.body ||
        elementVisuallyHidden(table)) return;
    var heading = table.previousElementSibling;
    if (!heading || !heading.matches("h1") || elementVisuallyHidden(heading) ||
        heading.querySelector("a, button, input, img, video, audio, iframe") ||
        Array.from(heading.querySelectorAll("*")).some(elementVisuallyHidden) ||
        document.body.querySelectorAll("h1").length !== 1) return;
    var text = normalizeText(heading.textContent || "");
    if (!text || normalizeText(best.root.textContent || "").indexOf(text) !== -1) return;
    var node = heading.nextSibling;
    while (node && node !== table) {
      if (node.nodeType === Node.TEXT_NODE && normalizeText(node.textContent || "")) return;
      node = node.nextSibling;
    }
    var html = sanitizedHtml(heading.outerHTML);
    var markdown = markdownFor(html).trim();
    if (!markdown) return;
    result.sourceOwnedListIntroductionMarkdown = markdown;
  }

  function listContent(metadata, options) {
    options = options || {};
    var pageTitles = [metadata.title, document.title];
    var best = bestListExtraction(metadata, pageTitles, options);
    sourceOwnedRecordMediaForItems(options.repeatedRecordCollection, best);
    var rankedMarkdown = best.markdown;
    var rankedItems = best.items;
    if (!best.sectionCount) best.items = listItemsWithLegacyTableRecords(best.root, best.items);
    var originalRendering = {
      markdown: best.markdown,
      descText: best.descText,
      renderedSections: best.renderedSections,
      renderedDescriptions: best.renderedDescriptions,
      sectionMarkdownWithDescription: best.sectionMarkdownWithDescription,
      sourceTableMarkdown: best.sourceTableMarkdown,
      sourceBodyMarkdown: best.sourceBodyMarkdown
    };
    renderSelectedListContent(best);
    var namedHeadingCount = Array.prototype.filter.call(best.root.querySelectorAll("h2, h3, h4"), function(heading) {
      return !heading.closest("article, li, [class*='card' i], [class*='item' i], [data-fetchutil-homepage-information]");
    }).length;
    var rootContext = normalizeText([location.pathname, document.title, metadata.title].join(" "));
    var docsRoot = /\b(?:docs?|documentation|api|library|libraries|reference|class|module|namespace|package)\b/i.test(rootContext);
    var substantialRoot = homepageRootPath() && !docsRoot && best.items.length >= 10 && normalizeText(rankedMarkdown).length >= 3000;
    var broadRootEvidence = substantialRoot ? 2 : 0;
    var headingRootEvidence = substantialRoot ? namedHeadingCount : 0;
    var portalSectionCount = Math.max(best.sectionCount || 0, headingRootEvidence, broadRootEvidence);
    var portalEvidenceItemCount = best.portalEvidenceItemCount == null ? rankedItems.length : best.portalEvidenceItemCount;
    var materializedItemCount = best.portalEvidenceMaterializedItemCount == null ? rankedItems.filter(function(item) {
      return !!materializedHttpUrl(item && item.url);
    }).length : best.portalEvidenceMaterializedItemCount;
    var portalEvidence = options.portalRoot && portalSectionCount >= 2 && portalEvidenceItemCount >= 4 && materializedItemCount >= 2 ? {
      namedSectionCount: portalSectionCount,
      canonicalCardCount: portalEvidenceItemCount
    } : null;
    if (portalEvidence && best.featuredResources && best.featuredResources.length) {
      var sectionRenderingProven = !best.sectionCount ||
        (originalRendering.renderedSections && originalRendering.renderedDescriptions &&
         sectionedListMarkdownWithDescriptions(originalRendering.renderedSections, originalRendering.renderedDescriptions) ===
           originalRendering.sectionMarkdownWithDescription);
      var mappedTableContext = listMappedTableContext(best.sourceOwnedTableContext, best.root);
      if (sectionRenderingProven && !mappedTableContext) {
        var featured = restoreHomepageFeaturedResources(best.root, best.featuredResources);
        if (featured.length) {
          Object.assign(best, originalRendering);
          if (best.sectionCount) {
            var featuredParts = featured.map(function(node) {
              return { node: node, markdown: markdownFor(node.innerHTML).trim() };
            }).filter(function(part) { return part.markdown; });
            best.renderedDescriptions = best.renderedDescriptions.concat(featuredParts);
            best.sectionMarkdownWithDescription =
              sectionedListMarkdownWithDescriptions(best.renderedSections, best.renderedDescriptions);
          }
          renderSelectedListContent(best);
        }
      }
    }
    discardHomepageFeaturedResourceMarkers(best.featuredResources);
    var excerpt = portalEvidence && metadata.declaredDescription || (best.items[0] ? best.items[0].text : metadata.excerpt);
    appendListFooterContactInformation(best, options.repeatedRecordCollection);

    var result = listItemsContentResult(metadata, {
      title: metadata.title || document.title,
      excerpt: excerpt,
      html: listHtmlWithoutUnsafeDestinations(best.root, best.sourceFooterContactGroups),
      textContent: best.markdown,
      markdown: best.markdown,
      items: best.items,
      portalRootEvidence: portalEvidence
    });
    result.listExtraction = best;
    preserveDirectTableHeading(result, best);
    if (best.sourceFooterContactGroups) sourceOwnedFooterContactResults.set(result, result.html);
    result.listArbitrationMarkdown = rankedMarkdown;
    if (best.sectionMarkdownWithDescription) result.sectionMarkdownWithDescription = best.sectionMarkdownWithDescription;
    return result;
  }
