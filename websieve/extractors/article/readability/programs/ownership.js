  function readabilityOwnedLinkedProgramBlocks(root, sourceClones) {
    var blocks = new WeakSet();
    var excluded = "nav, header, footer, aside, form, button, pre, code, details:not([open]), " +
      "[role='button'], [role='navigation'], [role='complementary'], [role='dialog'], " +
      "[role='toolbar'], [role='menu'], [role='banner'], [role='contentinfo']";
    sourceClones.forEach(function(clone, source) {
      if (source.localName !== "div" || clone.localName !== "div" || !root.contains(clone) ||
          source.closest(excluded) || elementSubtreeHidden(source) || clone.children.length !== 1) return;
      var program = clone.firstElementChild;
      if (program.localName !== "pre" || !normalizeText(program.textContent) ||
          program.querySelector("button, input, select, textarea, img, svg, iframe, table, [role='button']")) return;
      if (Array.from(clone.childNodes).some(function(node) {
        return node.nodeType === Node.TEXT_NODE && !!normalizeText(node.nodeValue);
      })) return;
      var originals = Array.from(source.querySelectorAll("pre")).filter(function(node) {
        return sourceClones.get(node) === program;
      });
      if (originals.length !== 1 || elementSubtreeHidden(originals[0]) ||
          cleanCodeText(originals[0].textContent) !== cleanCodeText(program.textContent)) return;
      var sourceLinks = Array.from(originals[0].querySelectorAll("a[href]")).filter(function(link) {
        return !elementSubtreeHidden(link) && !!materializedHttpUrl(link.getAttribute("href"));
      });
      var links = Array.from(program.querySelectorAll("a[href]"));
      if (!links.length || sourceLinks.length !== links.length ||
          !links.some(function(link) { return !!normalizeText(link.textContent); })) return;
      if (!links.every(function(link, index) {
        var original = sourceLinks[index];
        return cleanCodeText(original.textContent) === cleanCodeText(link.textContent) &&
          materializedHttpUrl(original.getAttribute("href")) === materializedHttpUrl(link.getAttribute("href"));
      })) return;
      blocks.add(clone);
    });
    return blocks;
  }

  function readabilityOwnedCodeExampleBlocks(root, sourceClones) {
    var blocks = new WeakSet();
    var excluded = "nav, header, footer, aside, form, button, details:not([open]), " +
      "[role='button'], [role='navigation'], [role='complementary'], [role='dialog'], " +
      "[role='toolbar'], [role='menu'], [role='banner'], [role='contentinfo']";
    sourceClones.forEach(function(clone, source) {
      if (source.localName !== "div" || clone.localName !== "div" || !root.contains(clone) ||
          source.closest(excluded) || elementSubtreeHidden(source)) return;
      var owner = source.closest("article, main, [role='main'], [itemprop~='articleBody']");
      var ownerClone = owner && sourceClones.get(owner);
      if (!ownerClone || !root.contains(ownerClone) || !ownerClone.contains(clone)) return;
      var programs = Array.from(source.children).filter(function(node) { return node.localName === "pre"; });
      if (programs.length !== 1 || elementSubtreeHidden(programs[0])) return;
      var program = sourceClones.get(programs[0]);
      if (!program || program.parentElement !== clone) return;
      // The reader normalizes highlighted code before this ownership check.
      // Project visibility into an inert document before applying that transform.
      var inert = document.implementation.createHTMLDocument("");
      var normalizedSource = cloneIntoDocument(programs[0], inert);
      if (!normalizedSource) return;
      pruneHiddenClone(programs[0], normalizedSource);
      normalizeCodeSurfaces(normalizedSource);
      if (!normalizedSource.isEqualNode(program) || !normalizeText(program.textContent) ||
          program.querySelector("button, input, select, textarea, img, svg, iframe, table, [role='button']")) return;
      if (Array.from(clone.childNodes).some(function(node) {
        return node.nodeType === Node.TEXT_NODE && !!normalizeText(node.nodeValue);
      })) return;
      if (Array.from(clone.children).some(function(child) {
        if (child === program) return false;
        if (child.localName === "p") {
          var sourceParagraph = Array.from(source.children).find(function(original) {
            return original.localName === "p" && sourceClones.get(original) === child;
          });
          if (!sourceParagraph || elementSubtreeHidden(sourceParagraph) ||
              child.querySelector("a, button, input, select, textarea, img, iframe")) return true;
          var paragraphProjection = cloneIntoDocument(sourceParagraph, inert);
          if (!paragraphProjection) return true;
          pruneHiddenClone(sourceParagraph, paragraphProjection);
          ["data-fetchutil-excerpt-source", "data-fetchutil-excerpt-body",
            "data-fetchutil-excerpt-summary", "data-fetchutil-excerpt-summary-root"].forEach(function(attribute) {
            if (child.hasAttribute(attribute)) paragraphProjection.setAttribute(attribute, child.getAttribute(attribute));
          });
          var provenance = child.getAttribute("data-fetchutil-reader-source-paragraph");
          if (provenance !== null) {
            paragraphProjection.setAttribute("data-fetchutil-reader-source-paragraph", provenance);
            if (!sourceParagraph.getAttribute("id") && child.hasAttribute("id")) {
              paragraphProjection.setAttribute("id", child.getAttribute("id"));
            }
          }
          return !paragraphProjection.isEqualNode(child);
        }
        if (child.localName !== "div" || !child.querySelector("button") ||
            child.querySelector("a, input, select, textarea, img, iframe, pre, p")) return true;
        function buttonControlsOnly(node) {
          if (node.nodeType === Node.TEXT_NODE) return !normalizeText(node.nodeValue);
          if (node.nodeType !== Node.ELEMENT_NODE) return true;
          if (node.localName === "button") return true;
          if (node.localName !== "div" && node.localName !== "span") return false;
          return Array.from(node.childNodes).every(buttonControlsOnly);
        }
        return !buttonControlsOnly(child);
      })) return;
      blocks.add(clone);
    });
    return blocks;
  }
