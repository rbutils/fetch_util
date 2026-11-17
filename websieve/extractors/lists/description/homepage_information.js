  function listHomepageInformationParts(root, items, includeWithoutItems) {
    if ((!items || !items.length) && !includeWithoutItems) return [];
    return Array.from(root.querySelectorAll("[data-fetchutil-homepage-information]")).map(function(aside) {
      var markdown = markdownFor(aside.innerHTML).trim();
      return { node: aside, markdown: markdown };
    }).filter(function(part) { return part.markdown; });
  }

  function listHomepageMetricGroupParts(extraction, descriptions) {
    var root = extraction.root;
    var items = extraction.items || [];
    if (!homepageRootPath() || !root || !root.matches("main, [role='main']") || !items.length) return [];

    var interfaces = "a, button, input, select, textarea, form, nav, header, footer, aside, menu, dialog, " +
      "details, summary, img, picture, video, audio, svg, canvas, object, iframe, script, style, template, " +
      "[hidden], [aria-hidden='true' i], [inert], [role], [tabindex], [contenteditable]:not([contenteditable='false' i]), " +
      "[aria-controls], [aria-haspopup], [aria-expanded], [aria-pressed], [aria-modal='true' i], " +
      "[data-fetchutil-homepage-information]";
    function interactive(node) {
      return Array.from(node.attributes || []).some(function(attribute) { return /^on/i.test(attribute.name); });
    }
    for (var owner = root; owner; owner = owner.parentElement) {
      if (interactive(owner) || listCardNodeHidden(owner) ||
          owner.matches("nav, header, footer, aside, menu, dialog, [hidden], " +
          "[aria-hidden='true' i], [inert], [tabindex], [contenteditable]:not([contenteditable='false' i]), " +
          "[aria-controls], [aria-haspopup], [aria-expanded], [aria-pressed], [aria-modal='true' i], " +
          "[role='navigation'], [role='button'], [role='dialog']")) return [];
      if (owner.matches("body, html")) break;
    }
    var parts = [];
    Array.from(root.children).forEach(function(section) {
      if (!section.matches("section") || listCardNodeHidden(section) || listNodeWithinClosedDisclosure(section) ||
          listChromeNode(section) || listExplicitAdvertisementOwner(section) || cookieChromeNode(section) ||
          section.matches(interfaces) || section.querySelector(interfaces) ||
          section.querySelector("[id], [name]")) return;
      if (items.some(function(item) {
        return [item.card, item.contentCard, item.sourceNode, item.orderNode].some(function(node) {
          return node && (section.contains(node) || node.contains(section));
        });
      })) return;
      if (descriptions.some(function(part) {
        return (part.sourceNodes || [part.node]).some(function(node) {
          return node && (section.contains(node) || node.contains(section));
        });
      })) return;
      var unsafe = [section].concat(Array.from(section.querySelectorAll("*"))).some(function(node) {
        var hints = [node.id, node.getAttribute("class"), node.getAttribute("aria-label"),
          node.getAttribute("data-testid")].join(" ");
        return interactive(node) || node.namespaceURI !== "http://www.w3.org/1999/xhtml" ||
          listCardNodeHidden(node) || listNodeWithinClosedDisclosure(node) ||
          node.matches(RELATED_CONTAINER_SELECTOR) || PROMO_ATTR_PATTERN.test(hints) ||
          listExplicitAdvertisementNode(node) || cookieChromeNode(node);
      });
      if (unsafe || section.children.length !== 1 || normalizeText(Array.from(section.childNodes).filter(function(node) {
        return node.nodeType === Node.TEXT_NODE;
      }).map(function(node) { return node.textContent; }).join(" "))) return;
      var group = section.firstElementChild;
      if (!group.matches("div") || Array.from(group.childNodes).some(function(node) {
        return node.nodeType === Node.TEXT_NODE && normalizeText(node.textContent);
      })) return;
      var entries = Array.from(group.children);
      if (entries.length < 3 || !entries.every(function(entry) {
        if (!entry.matches("div") || entry.children.length !== 2 ||
            Array.from(entry.childNodes).some(function(node) {
              return node.nodeType === Node.TEXT_NODE && normalizeText(node.textContent);
            })) return false;
        return Array.from(entry.children).every(function(field) {
          return field.matches("div, span") && !field.children.length && !!normalizeText(field.textContent) &&
            !genericListControlText(normalizeText(field.textContent)) &&
            !listNoiseText(normalizeText(field.textContent));
        });
      })) return;
      if (entries.filter(function(entry) {
        return homepageInformationMetricValue(entry.firstElementChild) &&
          /\p{L}{3}/u.test(normalizeText(entry.lastElementChild.textContent));
      }).length < 2) return;
      var markdown = entries.map(function(entry) {
        return Array.from(entry.children).map(function(field) {
          return markdownFor(field.innerHTML).trim();
        }).join(" — ");
      }).join("\n");
      if (markdown) parts.push({ node: section, markdown: markdown, homepageMetricGroup: true });
    });
    return parts;
  }
