  function homepageFeaturedResourceExcluded(node, boundary) {
    var controls = "nav, header, footer, form, menu, button, input, select, textarea, " +
      "[role~='navigation' i], [role~='menu' i], [role~='toolbar' i], [role~='button' i], " +
      "[role~='banner' i], [role~='contentinfo' i]";
    for (var owner = node; owner; owner = owner.parentElement) {
      var hints = [owner.id, owner.getAttribute("class"), owner.getAttribute("aria-label"),
        owner.getAttribute("data-testid")].join(" ");
      if (owner.matches(controls) || listExplicitAdvertisementNode(owner) ||
          PROMO_ATTR_PATTERN.test(hints) || cookieChromeNode(owner)) return true;
      if (owner === boundary) return false;
      if (owner.matches("body, html")) break;
    }
    return true;
  }

  function homepageFeaturedResourceAction(node) {
    var hints = [node.id, node.getAttribute("class"), node.getAttribute("aria-label"),
      node.getAttribute("data-testid")].join(" ");
    if (!/(?:^|[-_\s])(?:buy|purchase)[-_\s]+(?:button|link|action)(?:[-_\s]|$)/i.test(hints)) return false;
    if (node.querySelector("h1, h2, h3, h4, h5, h6, p, img, picture, video, audio, " +
        "article, section, aside, nav, form, button, input, select, textarea")) return false;
    var links = Array.from(node.querySelectorAll("a[href]"));
    var text = Array.from(node.querySelectorAll("*")).filter(function(child) {
      return !child.children.length && !child.matches("a");
    }).map(function(child) { return normalizeText(child.textContent); }).filter(Boolean).join(" ");
    var allText = (node.textContent || "").replace(/\s+/g, "");
    return links.length === 1 && !!materializedHttpUrl(links[0].getAttribute("href")) &&
      allText === text.replace(/\s+/g, "") &&
      /^(?:buy|purchase)(?:\s+now)?(?:\s+[$£€]\s?\d+(?:[.,]\d{2})?)?$/i.test(text);
  }

  function homepageFeaturedResourceFields(container, aside) {
    if (homepageFeaturedResourceExcluded(container, aside) ||
        container.querySelector("aside, nav, header, footer, form, menu, button, input, select, textarea, " +
          "iframe, [role~='navigation' i], [role~='menu' i], [role~='toolbar' i], [role~='button' i]")) return null;
    var descendants = Array.from(container.querySelectorAll("*"));
    if (descendants.some(function(node) {
      var hints = [node.id, node.getAttribute("class"), node.getAttribute("aria-label"),
        node.getAttribute("data-testid")].join(" ");
      return listExplicitAdvertisementNode(node) || PROMO_ATTR_PATTERN.test(hints);
    })) return null;

    var headings = Array.from(container.querySelectorAll("h1, h2, h3, h4, h5, h6"));
    var labels = headings.filter(function(heading) {
      return !heading.closest("a") && !heading.querySelector("a") && normalizeText(heading.textContent);
    });
    var titles = headings.filter(function(heading) {
      return !!(heading.closest("a[href]") || heading.querySelector("a[href]"));
    });
    var paragraphs = Array.from(container.querySelectorAll("p")).filter(function(paragraph) {
      return normalizeText(paragraph.textContent).length >= 30;
    });
    var images = Array.from(container.querySelectorAll("img[src]"));
    if (labels.length !== 1 || titles.length !== 1 || paragraphs.length !== 1 || images.length !== 1) return null;

    var title = titles[0];
    var paragraph = paragraphs[0];
    var image = images[0];
    var titleLink = title.closest("a[href]") || title.querySelector("a[href]");
    var imageLink = image.closest("a[href]");
    var paragraphLinks = Array.from(paragraph.querySelectorAll("a[href]"));
    var paragraphOwner = paragraph.closest("a[href]");
    if (paragraphOwner) paragraphLinks.unshift(paragraphOwner);
    if (!imageLink || paragraphLinks.length !== 1 || !titleLink.contains(title) && !title.contains(titleLink)) return null;
    var destination = materializedHttpUrl(titleLink.getAttribute("href"));
    if (!destination || new URL(destination).origin !== location.origin ||
        destination === location.href || !editorialAsideLinkUrl(titleLink) ||
        materializedHttpUrl(imageLink.getAttribute("href")) !== destination ||
        materializedHttpUrl(paragraphLinks[0].getAttribute("href")) !== destination ||
        !materializedHttpUrl(image.getAttribute("src"))) return null;
    var actions = Array.from(container.querySelectorAll("div")).filter(homepageFeaturedResourceAction);
    var links = Array.from(container.querySelectorAll("a[href]")).filter(function(link) {
      return !actions.some(function(action) { return action.contains(link); });
    });
    links = links.filter(function(link) {
      if (link === titleLink || link === imageLink || link === paragraphLinks[0]) return true;
      return !(link.nextElementSibling === paragraph && paragraph.contains(paragraphLinks[0]) &&
        !link.children.length && !normalizeText(link.textContent) && link.attributes.length === 1 &&
        materializedHttpUrl(link.getAttribute("href")) === destination);
    });
    if (links.length !== 3 || links.some(function(link) {
      return [titleLink, imageLink, paragraphLinks[0]].indexOf(link) === -1;
    })) return null;

    var fields = [labels[0], imageLink, titleLink, paragraph];
    if (fields.some(function(field) {
      return listNodeWithinClosedDisclosure(field) || homepageFeaturedResourceExcluded(field, container);
    })) return null;
    if (fields.some(function(field, index) {
      return fields.some(function(other, otherIndex) {
        return index !== otherIndex && (field.contains(other) || other.contains(field));
      });
    })) return null;
    var walker = document.createTreeWalker(container, NodeFilter.SHOW_TEXT);
    while (walker.nextNode()) {
      if (normalizeText(walker.currentNode.nodeValue) && !fields.concat(actions).some(function(owner) {
        return owner.contains(walker.currentNode);
      })) return null;
    }
    return fields.sort(function(left, right) {
      return left.compareDocumentPosition(right) & Node.DOCUMENT_POSITION_FOLLOWING ? -1 : 1;
    });
  }

  function preserveHomepageFeaturedResources(source, root, sourceClones, sourceFields) {
    var resources = [];
    if (!homepageRootPath()) return resources;
    source.querySelectorAll("aside").forEach(function(sourceAside) {
      var aside = sourceClones.get(sourceAside);
      if (!aside || !root.contains(aside) || aside.hasAttribute("data-fetchutil-editorial-aside") ||
          aside.hasAttribute("data-fetchutil-homepage-information") ||
          listNodeWithinClosedDisclosure(sourceAside) || listNodeWithinClosedDisclosure(aside) ||
          homepageFeaturedResourceExcluded(sourceAside, source) ||
          homepageFeaturedResourceExcluded(aside, root)) return;
      var candidates = [];
      aside.querySelectorAll("div, section").forEach(function(container) {
        var fields = homepageFeaturedResourceFields(container, aside);
        if (!fields) return;
        var physical = sourceFields.get(container);
        var physicalFields = physical && homepageFeaturedResourceFields(physical, sourceAside);
        if (!physicalFields || physicalFields.length !== fields.length ||
            physicalFields.some(function(field, index) {
              return sourceFields.get(fields[index]) !== field;
            })) return;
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

  function reserveHomepageFeaturedResources(root, resources) {
    return (resources || []).filter(function(entry) {
      if (!entry.placeholder || !root.contains(entry.placeholder) ||
          entry.fields.some(function(field) { return !field || !entry.placeholder.contains(field); })) return false;
      var marker = entry.placeholder.ownerDocument.createComment("fetch-util-featured-resource");
      entry.placeholder.replaceWith(marker);
      entry.marker = marker;
      return true;
    });
  }

  function restoreHomepageFeaturedResources(root, resources) {
    var restored = [];
    (resources || []).forEach(function(entry) {
      if (!entry.marker.parentNode || !root.contains(entry.marker)) return;
      var feature = entry.placeholder.ownerDocument.createElement("div");
      feature.setAttribute("data-fetchutil-homepage-information", "true");
      feature.setAttribute("data-fetchutil-featured-resource", "true");
      feature.setAttribute("data-fetchutil-preserve", "true");
      entry.fields.forEach(function(field) { feature.appendChild(field); });
      entry.marker.replaceWith(feature);
      restored.push(feature);
    });
    return restored;
  }

  function discardHomepageFeaturedResourceMarkers(resources) {
    (resources || []).forEach(function(entry) {
      if (entry.marker.parentNode) entry.marker.remove();
    });
  }
