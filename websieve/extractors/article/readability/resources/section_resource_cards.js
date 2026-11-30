  function readabilitySectionHeadingCardContainers(root, sourceClones) {
    var containers = new WeakSet();
    var excluded = "nav, header, footer, aside, form, button, details:not([open]), " +
      "[role='navigation'], [role='complementary'], [role='dialog'], [role='menu'], [role='toolbar']";
    sourceClones.forEach(function(clone, source) {
      var section = source.parentElement;
      if (source.localName !== "div" || clone.localName !== "div" || !root.contains(clone) ||
          !section || section.localName !== "section" || source.closest(excluded) ||
          !section.closest("article, main, [role='main'], [itemprop~='articleBody']") ||
          elementSubtreeHidden(source) ||
          source.querySelector("nav, aside, footer, form, button, input, select, textarea, iframe, object, embed")) return;
      var headings = Array.from(source.querySelectorAll("h2, h3, h4, h5, h6")).filter(function(node) {
        return !elementSubtreeHidden(node) && !!normalizeText(node.textContent);
      });
      var links = Array.from(source.querySelectorAll("a[href]")).filter(function(node) {
        return !elementSubtreeHidden(node);
      });
      var cardLinks = links.filter(function(link) {
        return Array.from(link.querySelectorAll("h2, h3, h4, h5, h6")).some(function(heading) {
          return !elementSubtreeHidden(heading) && !!normalizeText(heading.textContent);
        });
      });
      if (!headings.length || cardLinks.length < 2 || normalizeText(source.textContent) !== normalizeText(clone.textContent)) return;
      if (!headings.every(function(node) {
        var mapped = sourceClones.get(node);
        return mapped && clone.contains(mapped) && normalizeText(node.textContent) === normalizeText(mapped.textContent);
      })) return;
      if (!links.every(function(node) {
        var mapped = sourceClones.get(node);
        var href = (node.getAttribute("href") || "").trim();
        if (href.charAt(0) === "#") return mapped && mapped.getAttribute("href") === href;
        var destination = materializedHttpUrl(href);
        return destination && mapped && clone.contains(mapped) &&
          materializedHttpUrl(mapped.getAttribute("href")) === destination;
      })) return;
      if (!cardLinks.every(function(node) {
        var mapped = sourceClones.get(node);
        var destination = materializedHttpUrl(node.getAttribute("href"));
        return destination && mapped && clone.contains(mapped) &&
          materializedHttpUrl(mapped.getAttribute("href")) === destination;
      })) return;
      containers.add(clone);
    });
    return containers;
  }

  function readabilitySectionResourceCardGroups(root, sourceClones) {
    var groups = new Map();
    var excluded = "nav, header, footer, aside, form, button, details:not([open]), " +
      "[role='navigation'], [role='complementary'], [role='dialog'], [role='menu'], [role='toolbar']";
    sourceClones.forEach(function(clone, source) {
      if (source.localName !== "div" || clone.localName !== "div" || !root.contains(clone) ||
          source.closest(excluded) || elementSubtreeHidden(source)) return;
      var section = source.parentElement;
      var owner = section && section.closest("main, article, [role='main'], [itemprop~='articleBody']");
      if (!section || section.localName !== "section" || !owner || section.closest(excluded)) return;
      var headings = Array.from(section.children).filter(function(child) {
        return /^h[1-6]$/.test(child.localName) && !elementSubtreeHidden(child) && normalizeText(child.textContent);
      });
      if (!headings.length) return;
      var cards = Array.from(source.children).filter(function(child) { return !elementSubtreeHidden(child); });
      if (cards.length < 2 || cards.some(function(card) { return card.localName !== "section"; })) return;
      var valid = cards.every(function(card) {
        var mapped = sourceClones.get(card);
        if (!mapped || mapped.parentElement !== clone || card.closest(excluded) ||
            card.querySelector("nav, aside, footer, form, button, input, select, textarea, iframe, object, embed")) return false;
        var title = Array.from(card.querySelectorAll("h1, h2, h3, h4, h5, h6")).filter(function(node) {
          return !elementSubtreeHidden(node) && !!normalizeText(node.textContent);
        });
        var prose = Array.from(card.querySelectorAll("p")).filter(function(node) {
          return !elementSubtreeHidden(node) && !!normalizeText(node.textContent);
        });
        var links = Array.from(card.querySelectorAll("a[href]")).filter(function(node) { return !elementSubtreeHidden(node); });
        if (!title.length || !prose.length || !links.length || normalizeText(card.textContent) !== normalizeText(mapped.textContent)) return false;
        return links.every(function(link) {
          var mappedLink = sourceClones.get(link);
          var destination = materializedHttpUrl(link.getAttribute("href"));
          return destination && mappedLink && mapped.contains(mappedLink) &&
            materializedHttpUrl(mappedLink.getAttribute("href")) === destination;
        });
      });
      if (valid) groups.set(clone, source);
    });
    return groups;
  }

  function readabilitySectionDownloadGroups(root, sourceClones) {
    var groups = new WeakSet();
    var excluded = "nav, header, footer, aside, form, button, details:not([open]), " +
      "[role='navigation'], [role='complementary'], [role='dialog'], [role='menu'], [role='toolbar']";
    sourceClones.forEach(function(clone, source) {
      if (source.localName !== "div" || clone.localName !== "div" || !root.contains(clone) ||
          source.closest(excluded) || elementSubtreeHidden(source)) return;
      var section = source.parentElement;
      if (!section || section.localName !== "section" || section.closest(excluded) ||
          !section.closest("main, article, [role='main'], [itemprop~='articleBody']")) return;
      var headings = Array.from(section.querySelectorAll("h2, h3, h4, h5, h6")).filter(function(heading) {
        var mapped = sourceClones.get(heading);
        return heading.closest("section") === section && !source.contains(heading) &&
          !heading.closest(excluded) && !elementSubtreeHidden(heading) && mapped &&
          root.contains(mapped) && !!normalizeText(mapped.textContent) &&
          normalizeText(heading.textContent) === normalizeText(mapped.textContent);
      });
      if (!headings.length || source.children.length < 2 || source.children.length !== clone.children.length ||
          normalizeText(source.textContent) !== normalizeText(clone.textContent)) return;
      var valid = Array.from(source.children).every(function(link, index) {
        var mapped = sourceClones.get(link);
        if (link.localName !== "a" || !link.hasAttribute("download") || elementSubtreeHidden(link) ||
            mapped !== clone.children[index] || !mapped.hasAttribute("download") ||
            link.querySelector("a, button, input, select, textarea, form, nav, iframe, object, embed, [role], [hidden], [aria-hidden='true']:not(svg)") ||
            !link.querySelector("p")) return false;
        var destination = materializedHttpUrl(link.getAttribute("href"));
        return destination && materializedHttpUrl(mapped.getAttribute("href")) === destination &&
          normalizeText(link.textContent) === normalizeText(mapped.textContent);
      });
      if (valid) groups.add(clone);
    });
    return groups;
  }

  function sourceOwnedResourceOverviewRetained(content, candidate) {
    if (!content || content.contentType !== "article" || !content.html ||
        !candidate || candidate.contentType !== "list" || !candidate.listExtraction) return false;
    var extraction = candidate.listExtraction;
    if (!extraction.root || !extraction.sourceClones) return false;
    var groups = readabilitySectionResourceCardGroups(extraction.root, extraction.sourceClones);
    if (!groups.size) return false;

    var mains = Array.from(document.querySelectorAll("main, [role='main']")).filter(function(main) {
      return !elementSubtreeHidden(main) && !main.closest("nav, aside, footer, [role='navigation'], [role='complementary']");
    });
    if (mains.length !== 1) return false;
    var main = mains[0];
    if (main.querySelector("article, nav, aside, footer, [role='navigation'], [role='complementary']") ||
        !Array.from(groups.values()).every(function(group) { return main.contains(group); })) return false;

    var selected = document.createElement("div");
    selected.innerHTML = content.html;
    var renderedText = normalizeText(selected.textContent || "");
    var sourceText = normalizeText(main.textContent || "");
    if (!sourceText || renderedText.indexOf(sourceText) < 0) return false;

    var selectedResources = Array.from(selected.querySelectorAll("a[href], img[src]"));
    return Array.from(main.querySelectorAll("a[href], img[src]")).every(function(node) {
      if (elementSubtreeHidden(node)) return true;
      var attribute = node.localName === "a" ? "href" : "src";
      var url = materializedHttpUrl(node.getAttribute(attribute));
      if (!url) return false;
      var index = selectedResources.findIndex(function(match) {
        return match.localName === node.localName && materializedHttpUrl(match.getAttribute(attribute)) === url &&
          normalizeText(match.textContent || "") === normalizeText(node.textContent || "") &&
          (node.localName !== "img" || match.getAttribute("alt") === node.getAttribute("alt"));
      });
      if (index < 0) return false;
      selectedResources.splice(index, 1);
      return true;
    });
  }
