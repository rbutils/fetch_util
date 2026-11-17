  function homepageLinkedImageCollectionFields(container, aside, sourceClones) {
    if (!container.matches("section") || homepageFeaturedResourceExcluded(container, aside) ||
        listNodeWithinClosedDisclosure(container)) return null;

    var visibleContainer = sourceClones && sourceClones.get(container);
    function included(node) {
      if (!sourceClones) return true;
      var visible = sourceClones.get(node);
      return !!(visible && visibleContainer && (visible === visibleContainer || visibleContainer.contains(visible)));
    }
    for (var owner = container; owner; owner = owner.parentElement) {
      if (Array.from(owner.attributes).some(function(attribute) {
        var complementaryAside = owner === aside && attribute.name.toLowerCase() === "role" &&
          attribute.value.toLowerCase() === "complementary";
        return /^on/i.test(attribute.name) || (!complementaryAside &&
          /^(?:role|tabindex|contenteditable|aria-controls|aria-expanded|aria-haspopup)$/i.test(attribute.name));
      })) return null;
      if (owner === aside) break;
    }

    var headings = Array.from(container.querySelectorAll("h1, h2, h3, h4, h5, h6")).filter(included);
    if (headings.length !== 1 || headings[0].closest("a") || headings[0].querySelector("a") ||
        !normalizeText(headings[0].textContent) || genericListControlText(normalizeText(headings[0].textContent))) return null;
    var heading = headings[0];
    var links = Array.from(container.querySelectorAll("a[href]")).filter(included);
    if (links.length < 2 || links.some(function(link) {
      var destination = materializedHttpUrl(link.getAttribute("href"));
      var images = Array.from(link.querySelectorAll("img")).filter(included);
      if (!destination || new URL(destination).origin !== location.origin ||
          destination.split("#")[0] === location.href.split("#")[0] ||
          images.length !== 1 || normalizeText(link.textContent)) return true;
      var image = images[0];
      var title = normalizeText(image.getAttribute("alt"));
      return !title || genericListControlText(title) || looksLikeFooterLink(title, link.getAttribute("href")) ||
        !materializedHttpUrl(image.getAttribute("src")) ||
        PROMO_MEDIA_PATTERN.test(image.getAttribute("src")) ||
        listNodeWithinClosedDisclosure(link) || listNodeWithinClosedDisclosure(image);
    })) return null;
    var descendants = [container].concat(Array.from(container.querySelectorAll("*")).filter(included));
    if (descendants.some(function(node) {
      var hints = [node.id, node.getAttribute("class"), node.getAttribute("aria-label"),
        node.getAttribute("data-testid")].join(" ");
      return node.namespaceURI !== "http://www.w3.org/1999/xhtml" ||
        !node.matches("div, section, ul, ol, li, span, h1, h2, h3, h4, h5, h6, a[href], img") ||
        node.matches(RELATED_CONTAINER_SELECTOR) || listExplicitAdvertisementNode(node) ||
        PROMO_ATTR_PATTERN.test(hints) || cookieChromeNode(node) ||
        Array.from(node.attributes).some(function(attribute) {
          return /^on/i.test(attribute.name) || /^(?:role|tabindex|contenteditable|aria-controls|aria-expanded|aria-haspopup)$/i.test(attribute.name);
        }) ||
        (node.matches("a") && (!links.includes(node) || node.querySelector("a"))) ||
        (node.matches("img") && !links.some(function(link) { return link.contains(node); }));
    })) return null;

    var walker = document.createTreeWalker(container, NodeFilter.SHOW_TEXT);
    while (walker.nextNode()) {
      if (included(walker.currentNode) && normalizeText(walker.currentNode.nodeValue) &&
          !heading.contains(walker.currentNode)) return null;
    }
    var fields = [heading].concat(links);
    if (fields.some(function(field) {
      return homepageFeaturedResourceExcluded(field, container) || listNodeWithinClosedDisclosure(field);
    })) return null;
    return fields.sort(function(left, right) {
      return left.compareDocumentPosition(right) & Node.DOCUMENT_POSITION_FOLLOWING ? -1 : 1;
    });
  }

  function homepageLinkedImageCollectionInteractiveAncestor(aside, root) {
    for (var owner = aside.parentElement; owner; owner = owner.parentElement) {
      if (Array.from(owner.attributes).some(function(attribute) {
        return /^on/i.test(attribute.name) ||
          /^(?:tabindex|contenteditable|aria-controls|aria-expanded|aria-haspopup)$/i.test(attribute.name);
      })) return true;
      if (owner === root) return false;
    }
    return true;
  }

  function preserveHomepageLinkedImageCollections(source, root, sourceClones, sourceFields) {
    var resources = [];
    if (!homepageRootPath()) return resources;
    source.querySelectorAll("aside").forEach(function(sourceAside) {
      var aside = sourceClones.get(sourceAside);
      if (!aside || !root.contains(aside) || aside.hasAttribute("data-fetchutil-editorial-aside") ||
          aside.hasAttribute("data-fetchutil-homepage-information") ||
          listNodeWithinClosedDisclosure(sourceAside) || listNodeWithinClosedDisclosure(aside) ||
          homepageLinkedImageCollectionInteractiveAncestor(sourceAside, source) ||
          homepageLinkedImageCollectionInteractiveAncestor(aside, root) ||
          homepageFeaturedResourceExcluded(sourceAside, source) ||
          homepageFeaturedResourceExcluded(aside, root)) return;

      var candidates = [];
      aside.querySelectorAll("section").forEach(function(container) {
        var fields = homepageLinkedImageCollectionFields(container, aside);
        if (!fields) return;
        var physical = sourceFields.get(container);
        var physicalFields = physical && homepageLinkedImageCollectionFields(physical, sourceAside, sourceClones);
        if (!physicalFields || physicalFields.length !== fields.length ||
            physicalFields.some(function(field, index) { return sourceFields.get(fields[index]) !== field; })) return;
        candidates.push({ container: container, fields: fields });
      });
      var minimal = candidates.filter(function(candidate) {
        return !candidates.some(function(other) {
          return other !== candidate && candidate.container.contains(other.container);
        });
      });
      if (minimal.length !== 1) return;
      var placeholder = aside.ownerDocument.createElement("div");
      minimal[0].fields.forEach(function(field) { placeholder.appendChild(field); });
      aside.replaceWith(placeholder);
      resources.push({ placeholder: placeholder, fields: minimal[0].fields });
    });
    return resources;
  }
