  function readabilityContent(metadata) {
    if (typeof Readability !== "function") return null;

    try {
      var comments = visibleCommentMarkup(document);
      var clone = safeReadableDocumentClone();
      var sourceClones = new Map();
      pruneHiddenClone(document.documentElement, clone.documentElement, null, null, null, sourceClones);
      materializeArticleOwnedFooters(clone);
      stripSourceOwnedEngagementClusters(document.documentElement, clone.documentElement, sourceClones);
      var ownership = resolveCanonicalArticleBodyOwnership() || sourceOwnedSemanticArticleOwnership(metadata).ownership;
      var selectedOwner = ownership && ownership.titleIdentityProven !== false && sourceClones.get(ownership.ownerRoot);
      var physicalSections = prepareReaderPhysicalSections(clone, sourceClones, selectedOwner);
      if (selectedOwner && clone.body && selectedOwner !== clone.body && clone.body.contains(selectedOwner)) {
        clone.body.replaceChildren(selectedOwner);
      }
      stripSourceOwnedTerminalArticleFurniture(clone.documentElement, sourceClones);
      materializeEditorialPreviewImages(document.documentElement, clone.documentElement, sourceClones);
      materializeEditorialFrameLinks(document.documentElement, clone.documentElement, sourceClones);
      clone.querySelectorAll("a[href]").forEach(function(node) {
        if (articleCommentCountControl(node)) node.remove();
      });
      stripGoogleSourcePreferenceControl(document.documentElement, clone.documentElement, sourceClones);
      var conflictingSourceBylines = new Set();
      stripPublisherCtaNotes(clone);
      var excerptMarker = markReadabilityExcerptSources(clone);
      var sourceIdentities = markReadabilitySourceNodeProvenance(clone, sourceClones, excerptMarker);
      var nestedProseSections = prepareReaderNestedProseSections(clone, sourceClones, sourceIdentities);
      var sectionHeadings = readerSectionHeadingSnapshots(clone, metadata, sourceClones, sourceIdentities, excerptMarker);
      var declaredByline = normalizeText(readerTextBylineName(metadata && metadata.declaredByline || ""));
      if (declaredByline) {
        sourceClones.forEach(function(_readableClone, source) {
          if (source.localName !== "p" || elementSubtreeHidden(source)) return;
          var sourceMarker = [source.getAttribute("class"), source.id, source.getAttribute("itemprop"), source.getAttribute("rel")]
            .filter(Boolean).join(" ");
          if (!/(?:^|[\s_-])(?:author|byline|writers?)(?:$|[\s_-])/i.test(sourceMarker)) return;
          var visible = normalizeText(readerTextBylineName(source.textContent || ""));
          if (visible && visible.toLowerCase() !== declaredByline.toLowerCase()) conflictingSourceBylines.add(source);
        });
      }
      normalizeCodeSurfaces(clone);
      if (commentOnlyRoot(clone)) return null;
      prepareInlineArticleProse(clone);
      cleanupCookieChrome(clone);
      markTerminalArticleLinkCollections(clone);
      var mediaWikiLike = !!document.querySelector("#mw-content-text .mw-parser-output, #bodyContent .mw-parser-output, .mw-parser-output");
      if (!mediaWikiLike) cleanupAgentRoot(clone);
      cleanupGenericArticleRoot(clone);
      stripSourceOwnedCitationActions(clone.documentElement);
      var definitionClass = prepareReadabilityOwnedDefinitions(clone, sourceClones, excerptMarker);
      var cardActions = prepareReadabilityOwnedCardActions(clone, sourceClones, excerptMarker);
      var headingRoles = readabilityRetainedHeadingRoleSnapshots(clone, sourceClones, sourceIdentities);
      var linkedButtonBlocks = preserveLinkedResourceButtons(clone, sourceClones);
      preserveReadabilityDisclosureHeadings(clone, sourceClones);
      var reader = new Readability(clone);
      var checkByline = reader._checkByline;
      var bylineSource = inferredBylineSourceResolver(sourceClones, sourceIdentities, excerptMarker);
      // Readability removes accepted fields; retain their role before clone cleanup.
      reader._checkByline = function(node, matchString) {
        if (this._articleByline) return false;
        return inferredArticleBylineNode(bylineSource(node)) && checkByline.call(this, node, matchString);
      };
      preserveReadabilityOwnedReferenceBlocks(reader, selectedOwner, sourceClones);
      preserveReadabilityOwnedNamedSvgBlocks(reader, clone, sourceClones, excerptMarker);
      preserveReadabilityNumericStatistics(reader);
      var tableContext = preserveReadabilityDataTableSelection(reader, clone, sourceClones, metadata, sourceIdentities, headingRoles);
      preserveReadabilityOwnedCardSelection(reader, clone, ownership, sourceClones, sourceIdentities, headingRoles);
      preserveReadabilityOwnedResources(reader, clone, sourceClones, excerptMarker, cardActions.blocks, tableContext.blocks, linkedButtonBlocks);
      var headingCards = preserveReadabilityLinkedHeadingCards(reader, clone, sourceClones);
      var nestedHeadingMetadata = preserveReadabilityNestedHeadingMetadata(reader, clone, sourceClones);
      var article = reader.parse();
      if (!article || !article.content) return null;
      article.content = stripReadabilityNestedHeadingMetadataMarkers(article.content, nestedHeadingMetadata);
      article.content = restoreReadabilityIndicatorTables(article.content, tableContext.indicatorSnapshots);
      article.content = restoreReadabilityTableLeadHeadings(article.content, tableContext.leadSnapshots);
      article.content = restoreReadabilityLinkedHeadingCards(article.content, headingCards);
      if (normalizeText(article.textContent || "").length < 40) return null;
      article.content = stripReadabilityDefinitionClass(article.content, definitionClass);
      article.content = stripReadabilityDefinitionClass(article.content, cardActions.className);
      article.content = stripReadabilityDefinitionClass(article.content, cardActions.bodyClassName);
      article = restoreReaderPhysicalSections(article, physicalSections);
      article = restoreReaderNestedProseSections(article, nestedProseSections);
      article = sourceOwnedReaderRetainedHeadline(article, metadata, sourceClones, sourceIdentities, excerptMarker) || article;
      article = restoreReadabilityRetainedHeadingRole(article, headingRoles, sourceClones, sourceIdentities, excerptMarker);
      article = sourceOwnedReaderRetainedSections(article, sectionHeadings, sourceClones, sourceIdentities, excerptMarker);
      var sourceParagraphTemplate = document.createElement("template");
      sourceParagraphTemplate.innerHTML = article.content;
      var selectedSourceParagraphs = sourceOwnedReaderParagraphIdentitySources(
        sourceParagraphTemplate.content, sourceClones, sourceIdentities, excerptMarker
      );
      var readerBodyEvidence = sourceOwnedReaderSelectedParagraphs(
        sourceParagraphTemplate.content, sourceClones, sourceIdentities, excerptMarker, true
      );
      var sourceOwnedPublication = readabilityOwnedSelectedPublication(article, metadata, readerBodyEvidence);
      var excerpt = readabilityDataPublicationExcerpt(article, tableContext, sourceParagraphTemplate.content, sourceIdentities) ||
        readerSectionHeaderDateExcerpt(article, readerBodyEvidence, sectionHeadings) ||
        readabilityArticleExcerpt(article, metadata, excerptMarker, readerBodyEvidence);
      if (excerpt === article.excerpt && readerBodyEvidence && readerBodyEvidence.sourceParagraphs) {
        var normalizedExcerpt = normalizeText(excerpt || "");
        var readerBylineExcerpt = normalizedExcerpt &&
          (normalizedExcerpt === normalizeText(article.byline || "") ||
           normalizedExcerpt === normalizeText(metadata && metadata.declaredByline || ""));
        if (!readerBylineExcerpt) {
          excerpt = sourceOwnedReaderAdjacentHeaderExcerpt(article, readerBodyEvidence, metadata) || excerpt;
        }
      }
      if (!excerpt) excerpt = sourceOwnedReaderMissingExcerpt(article, metadata);
      article.content = readerSourceOwnedRestoreConflictingCredits(
        article, metadata, sourceClones, sourceIdentities, excerptMarker,
        readerBodyEvidence, conflictingSourceBylines
      );
      article.content = stripReadabilityExcerptMarkers(article.content, excerptMarker);
      article.content = stripReadabilitySourceNodeMarkers(article.content, excerptMarker, sourceIdentities);
      article.content = stripReadabilityLeadResourceMarkers(article.content, excerptMarker);
      article.content += comments;

      var content = {
        title: article.title || null,
        byline: article.byline || null,
        excerpt: excerpt,
        siteName: article.siteName || null,
        publishedTime: sourceOwnedPublication ? sourceOwnedPublication.publishedTime : article.publishedTime || null,
        html: article.content,
        textContent: article.textContent || "",
        readerMode: true,
        sourceOwnedPhysicalSections: article.sourceOwnedPhysicalSections === true,
        sourceOwnedArticleBoundary: article.sourceOwnedArticleBoundary === true,
        contentType: "article"
      };
      content.sourceOwnedArticlePublicationResolved = !!sourceOwnedPublication;
      Object.defineProperty(content, "sourceOwnedReaderParagraphSources", { value: selectedSourceParagraphs });
      Object.defineProperty(content, "sourceOwnedReaderBodyParagraphSources", {
        value: readerBodyEvidence && readerBodyEvidence.sourceParagraphs
      });
      Object.defineProperty(content, "sourceOwnedReaderUnmappedHeaderParagraphs", {
        value: readerBodyEvidence && readerBodyEvidence.unmappedHeaderParagraphs
      });
      Object.defineProperty(content, "sourceOwnedReaderUnmappedTrailingParagraphs", {
        value: readerBodyEvidence && readerBodyEvidence.unmappedTrailingParagraphs
      });
      return content;
    } catch (_error) {
      // Fall through to the shared article/list heuristics instead of aborting.
      return null;
    }
  }

  function sourceQuestionAnswerHeading(button) {
    var item = button.parentElement;
    var group = item && item.parentElement;
    if (!group || item.firstElementChild !== button || sourceOwnershipInChrome(button) ||
        button.closest("form, [role='menu'], [role='toolbar']")) return false;
    function questionItem(node) {
      var control = node.firstElementChild;
      if (!control || control.localName !== "button" || elementVisuallyHidden(control)) return false;
      var heading = control.querySelector("h1, h2, h3, h4, h5, h6");
      var answer = control.nextElementSibling;
      return !!(heading && /\?\s*$/.test(normalizeText(heading.textContent)) && answer &&
        answer.matches("p, div, section") && !elementVisuallyHidden(answer) && normalizeText(answer.textContent));
    }
    return questionItem(item) && Array.from(group.children).filter(questionItem).length >= 2;
  }

  function preserveReadabilityDisclosureHeadings(root, sourceClones) {
    sourceClones.forEach(function(clone, source) {
      if (!source || source.localName !== "button" || !clone || clone.localName !== "button" || !root.contains(clone)) return;
      var nestedHeadings = source.querySelectorAll("h1, h2, h3, h4, h5, h6");
      if (nestedHeadings.length) {
        var sourceQuestion = sourceQuestionAnswerHeading(source);
        var sourceContents = nestedDisclosureContents(source, sourceQuestion);
        var sourceNestedHeading = sourceContents && sourceContents.heading;
        var cloneNestedHeading = sourceNestedHeading && sourceClones.get(sourceNestedHeading);
        if (!cloneNestedHeading || !clone.contains(cloneNestedHeading) ||
            normalizeText(sourceNestedHeading.textContent) !== normalizeText(cloneNestedHeading.textContent)) return;
        preserveNestedDisclosureHeading(clone, sourceQuestion);
        return;
      }
      var sourceHeading = source.parentElement && source.parentElement.closest("h1, h2, h3, h4, h5, h6");
      var clonedHeading = sourceHeading && sourceClones.get(sourceHeading);
      if (!clonedHeading || !clonedHeading.contains(clone) || !root.contains(clonedHeading)) return;
      if (!source.closest("article, main, [role='main'], [itemprop~='articleBody' i]") ||
          source.closest("[inert], [aria-hidden='true'], pre, code, kbd, samp") ||
          linkedButtonInsideClosedBody(source) || elementVisuallyHidden(source)) return;
      if (source.querySelector("a, button, input, select, textarea, [contenteditable='true']")) return;
      var text = normalizeText(source.innerText || source.textContent || "");
      if (!meaningfulDisclosureHeading(source, sourceHeading, text) ||
          normalizeText(clone.textContent || "") !== text) return;
      var replacement = clone.ownerDocument.createElement("span");
      replacement.textContent = text;
      clone.replaceWith(replacement);
      sourceClones.set(source, replacement);
    });
  }

  function prepareInlineArticleProse(root) {
    root.querySelectorAll("p span, li span, blockquote span, p font, li font, blockquote font").forEach(function(node) {
      if (node.querySelector("p, li, blockquote, div, ul, ol, table, pre")) return;
      node.replaceWith.apply(node, Array.prototype.slice.call(node.childNodes));
    });
  }
