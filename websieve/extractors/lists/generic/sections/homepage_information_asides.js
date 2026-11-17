  function homepageInformationCatalogEntry(entry) {
    var heading = entry.querySelector("h1, h2, h3, h4, h5, h6");
    var paragraph = entry.querySelector("p");
    return !!(entry.querySelector("img[src]") && heading && paragraph &&
      normalizeText(heading.textContent || "") && normalizeText(paragraph.textContent || "") &&
      !listNodeWithinClosedDisclosure(heading) && !listNodeWithinClosedDisclosure(paragraph));
  }

  function homepageInformationMetricValue(node) {
    var text = normalizeText(node.textContent || "");
    return !node.children.length && /\d/.test(text) && /^[\d.,+\-%\s]+$/.test(text);
  }

  function homepageInformationMetricEntry(entry) {
    var leaves = Array.from(entry.querySelectorAll("div, span, dt, dd, th, td")).filter(function(node) {
      return !node.children.length && !listNodeWithinClosedDisclosure(node);
    });
    var label = leaves.some(function(node) {
      var text = normalizeText(node.textContent || "");
      return /\p{L}{3}/u.test(text) && !genericListControlText(text);
    });
    var value = leaves.some(homepageInformationMetricValue);
    return label && value;
  }

  function homepageInformationGroup(aside, entryMatches) {
    return Array.from(aside.querySelectorAll("div, section, ul, ol")).some(function(group) {
      if (listNodeWithinClosedDisclosure(group)) return false;
      var entries = Array.from(group.children);
      return entries.length >= 3 && entries.every(function(entry) {
        return entry.tagName === entries[0].tagName && entryMatches(entry);
      });
    });
  }

  function homepageInformationOwnerExcluded(owner) {
    for (var node = owner; node && !node.matches("body, html"); node = composedDomParent(node)) {
      if (node.matches("nav, header, footer, aside, form, menu, [role='navigation'], [role='complementary'], [role='banner'], [role='contentinfo']")) return true;
      if (node !== owner && (listChromeNode(node) || listExplicitAdvertisementNode(node))) return true;
    }
    return false;
  }

  function preserveHomepageInformationAsides(source, root, sourceClones) {
    root.querySelectorAll("[data-fetchutil-homepage-information]").forEach(function(node) {
      node.removeAttribute("data-fetchutil-homepage-information");
    });
    source.querySelectorAll("aside").forEach(function(sourceAside) {
      var aside = sourceClones.get(sourceAside);
      if (!aside || !root.contains(aside)) return;
      var owner = aside.parentElement;
      if (!owner || !owner.matches("main, [role='main']") ||
          !sourceAside.parentElement || !sourceAside.parentElement.matches("main, [role='main']") ||
          homepageInformationOwnerExcluded(sourceAside.parentElement) ||
          aside.matches("[role], [aria-label*='sidebar' i]") ||
          listNodeWithinClosedDisclosure(sourceAside) || listNodeWithinClosedDisclosure(aside) ||
          listChromeNode(aside) || listExplicitAdvertisementOwner(aside) || cookieChromeNode(aside)) return;
      var attrs = [aside.id || "", aside.getAttribute("class") || "", aside.getAttribute("aria-label") || ""].join(" ");
      if (PROMO_ATTR_PATTERN.test(attrs) ||
          aside.matches(RELATED_CONTAINER_SELECTOR) || aside.querySelector(RELATED_CONTAINER_SELECTOR) ||
          aside.querySelector("[hidden], details:not([open]), a[href], button, input, select, textarea, form, nav, aside, iframe, [role='button'], [role='navigation']")) return;
      var unsafeDescendant = Array.from(aside.querySelectorAll("[id], [class], [role], [aria-label], [data-testid]")).some(function(node) {
        var hints = [node.id || "", node.getAttribute("class") || "", node.getAttribute("aria-label") || "", node.getAttribute("data-testid") || ""].join(" ");
        return listExplicitAdvertisementNode(node) || PROMO_ATTR_PATTERN.test(hints) ||
          (!homepageInformationMetricValue(node) && listChromeNode(node)) || cookieChromeNode(node);
      });
      if (unsafeDescendant) return;
      if (homepageInformationGroup(aside, homepageInformationCatalogEntry) ||
          homepageInformationGroup(aside, homepageInformationMetricEntry)) {
        aside.setAttribute("data-fetchutil-homepage-information", "true");
      }
    });
    return root;
  }
