  function genericListMayReplace(candidate, focalArticleRoute) {
    var cachedFocal = candidate && (candidate.focalPermalinkContent || focalArticleRoute) &&
      (candidate.contentType === "article" || candidate.contentType === "medical");
    return candidate && !candidate.hostAware && !candidate.docsLike &&
      !cachedFocal && !articleRouteFocalContent(candidate);
  }

  function emptyListCandidateLosesContent(current, candidate) {
    if (!candidate || candidate.contentType !== "list") return false;
    var candidateText = normalizeText(candidate.markdown || candidate.textContent || "");
    var currentText = normalizeText(current && (current.markdown || current.textContent) || "");
    var itemCount = candidate.itemCount || 0;
    if (candidate.listExtraction && Array.isArray(candidate.listExtraction.items)) {
      itemCount = Math.max(itemCount, candidate.listExtraction.items.length);
    }
    if (Array.isArray(candidate.listSourceItems)) {
      itemCount = Math.max(itemCount, candidate.listSourceItems.length);
    }
    if (!itemCount && candidate.html) {
      var candidateRoot = document.createElement("div");
      candidateRoot.innerHTML = candidate.html;
      itemCount = Array.prototype.filter.call(candidateRoot.querySelectorAll("table a[href], .itemlist a[href]"), function(link) {
        return !!materializedHttpUrl(link.getAttribute("href"));
      }).length;
    }
    return !candidateText && itemCount === 0 && !!currentText;
  }

  function cachedFocalArticleContent(candidate, focalArticleRoute) {
    return !!(candidate && (candidate.focalPermalinkContent || focalArticleRoute) &&
      (candidate.contentType === "article" || candidate.contentType === "medical"));
  }

  function preserveSourceOwnedListIntroduction(content, candidate) {
    var extraction = candidate && candidate.listExtraction;
    var selected = extraction && extraction.sourceNode;
    if (!content || !content.readerMode || !content.html || !selected || !selected.isConnected) return;
    var main = selected.closest("main, [role='main']");
    if (!main || elementSubtreeHidden(main) ||
        Array.from(document.querySelectorAll("main, [role='main']")).filter(function(node) {
          return !elementSubtreeHidden(node);
        }).length !== 1) return;
    var headings = Array.from(main.querySelectorAll("h1")).filter(function(node) {
      return !elementVisuallyHidden(node);
    });
    if (headings.length !== 1) return;
    var heading = headings[0];
    var section = heading.closest("section");
    if (!section || !main.contains(section) || section.contains(selected) ||
        heading.closest("nav, header, footer, aside, article, [role='navigation'], [role='complementary']") ||
        section.closest("nav, header, footer, aside, article, [role='navigation'], [role='complementary']") ||
        elementSubtreeHidden(section)) return;
    var branch = selected;
    while (branch.parentElement && branch.parentElement !== section.parentElement && branch !== main) {
      branch = branch.parentElement;
    }
    if (branch.parentElement !== section.parentElement) return;
    for (var sibling = section.nextElementSibling; sibling && sibling !== branch; sibling = sibling.nextElementSibling) {
      if (normalizeText(sibling.textContent || "") || sibling.querySelector("a, img, video, audio, iframe, form, button, input")) return;
    }
    if (sibling !== branch) return;
    var introduction = heading.parentElement;
    if (!introduction || !section.contains(introduction) || heading !== introduction.firstElementChild) return;
    var paragraphs = Array.from(introduction.children).filter(function(node) { return node.matches("p"); });
    if (!paragraphs.length || paragraphs.some(function(node) { return elementSubtreeHidden(node); })) return;
    var witnesses = [heading].concat(paragraphs);
    var elements = witnesses.reduce(function(all, node) {
      return all.concat([node], Array.from(node.querySelectorAll("*")));
    }, []);
    if (elements.some(function(node) {
      return elementVisuallyHidden(node) || !node.matches("div, h1, p, span, strong, em, b, i, br, code");
    })) return;
    if (!normalizeText(heading.textContent || "") ||
        paragraphs.some(function(node) { return !normalizeText(node.textContent || ""); })) return;
    var reader = document.createElement("div");
    reader.innerHTML = content.html;
    var selectedRoot = document.createElement("div");
    selectedRoot.innerHTML = candidate.html || "";
    if (witnesses.some(function(node) {
      var text = normalizeText(node.textContent || "");
      var matches = Array.from(reader.querySelectorAll(node.localName)).filter(function(copy) {
        return normalizeText(copy.textContent || "") === text;
      });
      return matches.length !== 1 || Array.from(selectedRoot.querySelectorAll(node.localName)).some(function(copy) {
        return normalizeText(copy.textContent || "") === text;
      });
    })) return;
    var html = sanitizedHtml(witnesses.map(function(node) { return node.outerHTML; }).join(""));
    var markdown = markdownFor(html).trim();
    if (!markdown) return;
    var listText = candidate.textContent || "";
    candidate.html = html + candidate.html;
    candidate.sourceOwnedListIntroductionMarkdown = markdown;
    candidate.textContent = normalizeText(witnesses.map(function(node) {
      return node.textContent || "";
    }).join(" ") + " " + listText);
  }

  function selectIndexListCandidate(content, metadata, options) {
    options = options || {};
    var readProbe = listPageProbeRead(content);
    var repeatedCollection = options.repeatedCollection;
    var materialResultsOwner = options.materialResultsOwner;
    var institutionalCaseIndex = options.institutionalCaseIndex;
    var indexListAllowed = indexListCandidateAllowed(content,
      !!(repeatedCollection && repeatedCollection.queryDirectoryOverride) || !!materialResultsOwner) &&
      !options.listArticleOwnershipConflict;
    var sourceOwnedIndex = indexListAllowed && options.strongArticle &&
      !cachedFocalArticleContent(content, options.focalArticleRoute) && sourceOwnedListAgainstReader(content, metadata);
    var candidate = null;

    if (indexListAllowed && materialResultsOwner) {
      candidate = listContent(metadata, {
        sourceOwner: materialResultsOwner.owner,
        materialResultsOwner: materialResultsOwner
      });
    } else if (indexListAllowed && dominantIndexListPage(content, readProbe)) {
      candidate = repeatedCollection ? listContent(metadata, {
        repeatedRecordCollection: repeatedCollection
      }) : listContent(metadata, institutionalCaseIndex ? {
        sourceOwner: institutionalCaseIndex.root,
        institutionalCaseIndex: institutionalCaseIndex
      } : undefined);
    } else if (indexListAllowed && (sourceOwnedIndex || isProbablyListPage(content, readProbe) || options.articleBodyCollection || repeatedCollection) &&
        (likelyListPath() || repeatedCollection ||
          (!cachedFocalArticleContent(content, options.focalArticleRoute) && !articleRouteFocalContent(content))) &&
        (!options.strongArticle || sourceOwnedIndex || repeatedCollection)) {
      candidate = repeatedCollection ? listContent(metadata, {
        repeatedRecordCollection: repeatedCollection
      }) : (sourceOwnedIndex || listContent(metadata, institutionalCaseIndex ? {
        sourceOwner: institutionalCaseIndex.root,
        institutionalCaseIndex: institutionalCaseIndex
      } : undefined));
    }

    var materialResultsCoverage = null;
    function materialResultsCandidateOwnershipProven(value) {
      if (materialResultsCoverage === null) {
        materialResultsCoverage = !!(materialResultsOwner && materialResultsCandidateCoversSource(materialResultsOwner, value));
      }
      return materialResultsCoverage;
    }

    if (candidate && !emptyListCandidateLosesContent(content, candidate) &&
        !(options.supportingProductCollection && content.contentType === "article") &&
        !sourceMaterialBlocksListCandidate(content, candidate, metadata) &&
        !sourceOwnedFallbackListLoss(content, candidate) &&
        !sourceOwnedPhysicalSectionsListLoss(content, candidate) &&
        (!repeatedCollection || repeatedRecordCandidateCoversOwner(candidate, repeatedCollection) ||
          materialResultsCandidateOwnershipProven(candidate)) &&
        !selectedArticleHasExplicitDetailOwnership(content, metadata, candidate) &&
        (!materialResultsOwner || materialResultsCandidateOwnershipProven(candidate))) {
      preserveSourceOwnedListIntroduction(content, candidate);
      return { content: candidate, materialResultsCandidateAccepted: !!materialResultsOwner };
    }
    return { content: content, materialResultsCandidateAccepted: false };
  }
