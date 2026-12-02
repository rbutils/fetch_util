  function contentBodyMarkdown(content) {
    var markdown = content.markdown;
    var allowArticleMailto = inlineArticleMailtoMaySurviveUntilFinalType(content);
    if (content.focalPublicPreview && content.html) markdown = markdownFor(sanitizedHtml(content.html, true), true, allowArticleMailto);
    else if (!markdown && content.html) markdown = markdownFor(sanitizedHtml(content.html), false, allowArticleMailto);
    return cleanupMarkdownNoise(markdown || content.textContent || "").trim();
  }

  function contentMarkdownWithDetails(body, title, details) {
    var heading = title ? "# " + title : "";
    var lines = body.split("\n");
    var firstHeading = lines[0].match(/^#{1,6}[ \t]+(.+)$/);
    if (firstHeading && normalizeText(firstHeading[1]) === normalizeText(title)) {
      heading = lines.shift();
      body = lines.join("\n").trim();
    }
    return [heading, details, body].filter(Boolean).join("\n\n");
  }

  function convertMarkdownRoot(root, allowSerializedOwnedPublicPreviews, allowArticleMailto, preserveCleanedRoot, convertRoot, preserveOwnedTableMaterial, populatedTargetCollector) {
    pruneClosedMarkdownDisclosures(root);
    var populatedSpans = populatedTargetCollector ? prepareMarkdownPopulatedSpanTargets(root) : null;
    var populatedTargetPrefix = populatedTargetCollector ? emptyMarkdownNamedTargetPrefix(root) : null;
    var namedTargets = prepareMarkdownNamedTargets(root);
    var frameReferences = markdownFrameReferences(root);
    materializeMarkdownVideoReferences(root);
    materializeMarkdownSvgText(root);
    preserveAccessibleLinkLabels(root);
    mergeAdjacentCitationLetters(root);
    preserveInlineProse(root);
    mergeAdjacentEmphasis(root);
    preserveLiteralInlineCode(root);
    if (!preserveCleanedRoot) cleanupAgentRoot(root, allowSerializedOwnedPublicPreviews);
    namedTargets = materializeMarkdownHeadingTargets(root, namedTargets);
    materializeMarkdownFrameReferences(root, frameReferences);
    preserveUnlabeledMarkdownDestinations(root);
    // Later token namespaces must account for material removed into earlier snapshots.
    var literalDestinationPrefix = "FETCHUTILLITERALDESTINATION";
    var namespaceSource = root.outerHTML;
    while (namespaceSource.indexOf(literalDestinationPrefix) >= 0) literalDestinationPrefix += "OWNED";
    var responsiveImagePrefix = responsiveImageTokenPrefix(root);
    var blockMaterialTables = prepareBlockMaterialTables(root, allowArticleMailto, preserveOwnedTableMaterial);
    var blockMaterialLinks = prepareBlockMaterialLinks(root, allowArticleMailto);
    normalizeCodeBlocks(root);
    var blockOwnedPrograms = prepareBlockOwnedLiteralPrograms(root);
    preserveWholeInlineCodeLinks(root);
    preserveStructuredCardLinks(root);
    unwrapWrapperDivs(root);
    materializeMarkdownHeadingLayouts(root);
    separateAdjacentInlineLinks(root);
    namedTargets = materializeMarkdownAnchorTargets(root, namedTargets, blockMaterialLinks);
    materializeHttpAttributes(root, false, allowArticleMailto !== false);
    var literalDestinations = prepareLiteralDestinationMarkdown(root, blockMaterialLinks, literalDestinationPrefix);
    var responsiveImages = prepareResponsiveImageMarkdown(root, responsiveImagePrefix);

    var literalPrograms = prepareLiteralCodePrograms(root);
    if (populatedSpans) namedTargets = materializeMarkdownPopulatedSpanTargets(root, populatedSpans, namedTargets, populatedTargetPrefix);

    var service = new TurndownService({
      headingStyle: "atx",
      preformattedCode: true,
      codeBlockStyle: "fenced",
      bulletListMarker: "-",
      hr: "---",
      emDelimiter: "_"
    });
    addLiteralEntityDestinationRule(service);
    var preparedTables = null;
    var prepareLinkBoundaries = prepareMarkdownLinkBoundaryEscaping(service);
    var prepareCodeLinkWhitespace = prepareLinkedInlineCodeWhitespace(service);
    service.options.fetchUtilPrepareRoot = function(normalizedRoot) {
      prepareLinkBoundaries(normalizedRoot);
      prepareCodeLinkWhitespace(normalizedRoot);
      preparedTables = prepareDataTableMarkdown(normalizedRoot);
    };
    service.remove(["script", "style", "noscript", "template"]);
    service.addRule("disclosureBlocks", {
      filter: ["details", "summary"],
      replacement: function(content) {
        return "\n\n" + content.trim() + "\n\n";
      }
    });
    addIntrawordEmphasisRule(service);
    addOrderedListContinuationRule(service);
    preserveLiteralAngleText(service);

    service.addRule("tables", {
      filter: function(node) {
        return node.nodeName === "TABLE";
      },
      replacement: function(content, node) {
        var blockMaterial = blockMaterialTableToken(node, blockMaterialTables);
        if (blockMaterial !== null) return "\n\n" + blockMaterial + "\n\n";
        var prepared = preparedDataTableMarkdown(node, preparedTables);
        if (prepared !== null) return "\n\n" + prepared + "\n\n";
        return "\n\n" + tableToMarkdown(node, content) + "\n\n";
      }
    });

    service.addRule("preformatted", {
      filter: function(node) {
        return node.nodeName === "PRE";
      },
      replacement: function(_content, node) {
        var programKey = node.getAttribute(literalPrograms.attribute);
        if (programKey !== null) {
          var program = literalPrograms.programs[Number(programKey)];
          if (program) return program.html ? "\n\n" + program.html + "\n\n" : fencedCodeBlock(program.language, program.text);
        }
        var code = node.querySelector("code");
        var text = cleanCodeText(code ? code.textContent : node.textContent, true);
        if (!text) return "\n\n";
        var language = (code && code.getAttribute("data-language")) || guessCodeLanguage(code || node);
        return fencedCodeBlock(language, text);
      }
    });
    addBlockOwnedLiteralProgramRule(service, blockOwnedPrograms);

    service.addRule("blockCodeWrappers", {
      filter: function(node) {
        return node.nodeName === "CODE" && node.querySelector("pre");
      },
      replacement: function(content) {
        return "\n\n" + content.trim() + "\n\n";
      }
    });

    addMarkdownImageRule(service, responsiveImages);

    function legalCitationAnchor(node) {
      var href = node.getAttribute("href") || "";
      var text = normalizeText(node.textContent || "");
      if (!text || !href) return false;
      if (/govinfo\.gov\/link\/(?:uscode|plaw|statute)|ecfr\.gov\/current\/title-\d+/i.test(href)) {
        return /^(?:\d+\s+U\.?S\.?C\.?\s+)?[\dA-Za-z][\dA-Za-z.\-(),\s]*(?:\s+(?:note|nt\.?))?[,]?$/.test(text) ||
          /^(?:Pub\.\s*L\.|Section\s+\d)/i.test(text);
      }
      return /^(?:\d+\s+U\.?S\.?C\.?\s+)[\dA-Za-z][\dA-Za-z.\-(),\s]*(?:\s+(?:note|nt\.?))?[,]?$/.test(text);
    }

    service.addRule("legalCitationLinks", {
      filter: function(node) {
        return node.nodeName === "A" && legalCitationAnchor(node);
      },
      replacement: function(_content, node) {
        var href = node.getAttribute("href") || "";
        var text = normalizeText(node.textContent || "").replace(/\s+([,;:.])/g, "$1").replace(/\s+-\s+/g, "-");
        if (!href || !text) return text;
        return markdownLink(text.replace(/[\\[\]]/g, ""), href);
      }
    });

    service.addRule("paragraphLikeDivs", {
      filter: paragraphLikeDiv,
      replacement: function(content) {
        var text = normalizeText(content);
        if (!text) return "";
        return "\n\n" + content.trim() + "\n\n";
      }
    });

    service.addRule("structuredCardField", {
      filter: function(node) {
        return node.nodeType === 1 && node.hasAttribute("data-fetch-util-structured-card-field");
      },
      replacement: function(content) {
        return "\n\n" + STRUCTURED_CARD_FIELD_MARKER + content.trim() + "\n\n";
      }
    });

    service.addRule("blockLabelLinks", {
      filter: function(node) {
        return node.nodeName === "A" && node.querySelector("div, p, figure") &&
          !node.querySelector("pre, table, ul, ol, h1, h2, h3, h4, h5, h6");
      },
      replacement: function(content, node) {
        // Removing a destination does not remove the source-owned block boundaries.
        if (!listPresentationUrl(node.getAttribute("href"))) return "\n\n" + content.trim() + "\n\n";
        // Markdown link labels cannot contain the blank lines introduced by block children.
        var label = content.trim().replace(/\s*\n+\s*/g, " ");
        return markdownLinkWithFormattedLabel(label, node.getAttribute("href"));
      }
    });

    service.addRule("headingCardLinks", {
      filter: headingCardLinkNode,
      replacement: function(content, node) {
        // Associate the destination with the card's heading without flattening its body.
        var body = headingCardLinkMarkdown(content.trim(), node.getAttribute("href"));
        return "\n\n" + body + "\n\n";
      }
    });

    // Strip inline-styled elements that Turndown would otherwise pass through as raw HTML
    service.addRule("stripStyledInlineElements", {
      filter: function(node) {
        if (node.nodeType !== 1) return false;
        var tag = node.nodeName;
        // Always strip FONT tags (they carry color/size attrs that produce raw HTML)
        if (tag === "FONT") return true;
        if (tag === "A" || tag === "SPAN" || tag === "B" || tag === "I" || tag === "U" || tag === "EM" || tag === "STRONG" || tag === "MARK") {
          return !!node.getAttribute("style");
        }
        return false;
      },
      replacement: function(content) {
        return content;
      }
    });

    addBlockMaterialLinkRule(service, blockMaterialLinks);
    addLiteralDestinationRule(service, literalDestinations);
    addMarkdownNamedAnchorRule(service, namedTargets);
    addMarkdownNamedSpanRule(service, namedTargets);
    var converted = convertRoot ? convertRoot(service, root) : service.turndown(root);
    var protectedMarkdown = protectMarkdownFences(converted);
    var md = protectedMarkdown.markdown.replace(/\n{3,}/g, "\n\n").trim();
    // Strip residual raw HTML tags outside of code blocks
    md = md.replace(/(```[\s\S]*?```|`[^`\n]+`)|<\/?[a-z][^>]*>/gi, function(match, codeBlock, offset, text) {
      return codeBlock || markdownEscapedAt(text, offset) ? match : "";
    });
    var restored = restoreMarkdownFences(md.replace(/\n{3,}/g, "\n\n").trim(), protectedMarkdown);
    var material = restoreBlockMaterialTables(restoreBlockMaterialLinks(restored, blockMaterialLinks), blockMaterialTables);
    var destinations = restoreLiteralDestinationMarkdown(restoreResponsiveImageMarkdown(material, responsiveImages), literalDestinations);
    return restoreEmptyMarkdownNamedTargets(destinations, namedTargets, populatedTargetCollector);
  }

  function paragraphLikeDiv(node) {
    if (node.nodeName !== "DIV") return false;
    var text = normalizeText(node.textContent);
    if (!text || text.length < 20) return false;
    return !node.querySelector("div, p, table, ul, ol, h1, h2, h3, h4, h5, h6, pre, blockquote, article, section");
  }

  function preserveInlineProse(root) {
    root.querySelectorAll("font, span, a[style], b[style], i[style], u[style], em[style], strong[style], mark[style]").forEach(function(node) {
      node.removeAttribute("style");
    });

    root.querySelectorAll("font, p > span, li > span, blockquote > span").forEach(function(node) {
      node.replaceWith.apply(node, Array.prototype.slice.call(node.childNodes));
    });
  }
