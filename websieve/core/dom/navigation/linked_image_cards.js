  function linkedImageCardInteraction(node) {
    return node.matches("nav, header, footer, aside, menu, form, button, input, select, textarea, dialog, " +
      "[role='navigation'], [role='menu'], [role='menubar'], [role='menuitem'], [role='toolbar'], " +
      "[role='banner'], [role='contentinfo'], [role='complementary'], [role='button'], [role='tab'], " +
      "[role='tablist'], [role='dialog'], [contenteditable]:not([contenteditable='false']), [tabindex], " +
      "[aria-controls], [aria-expanded], [aria-haspopup], [aria-modal='true']") ||
      Array.from(node.attributes || []).some(function(attribute) { return /^on/i.test(attribute.name); });
  }

  function linkedImageCardContext(node) {
    for (var current = node; current && current.nodeType === 1; current = current.parentElement) {
      if (linkedImageCardInteraction(current) || listChromeNode(current) ||
          listExplicitAdvertisementNode(current) || genericListInteractionOwner(current)) return false;
    }
    return !listNodeWithinClosedDisclosure(node);
  }

  function linkedImageCard(link) {
    if (!link.matches("a[href]") || !materializedHttpUrl(link.getAttribute("href")) ||
        elementVisuallyHidden(link) || !linkedImageCardContext(link)) return false;
    var elements = Array.from(link.querySelectorAll("*"));
    if (elements.some(function(node) {
      return node.namespaceURI !== "http://www.w3.org/1999/xhtml" ||
        linkedImageCardInteraction(node) || listChromeNode(node) || listExplicitAdvertisementNode(node) ||
        !node.matches("div, span, h1, h2, h3, h4, h5, h6, strong, em, b, i, img") ||
        elementVisuallyHidden(node);
    })) return false;
    var headings = link.querySelectorAll("h1, h2, h3, h4, h5, h6");
    var images = link.querySelectorAll("img");
    if (headings.length !== 1 || images.length !== 1 || headings[0].contains(images[0])) return false;
    var title = normalizeText(headings[0].textContent || "");
    var alt = normalizeText(images[0].getAttribute("alt") || "");
    if (!title || title !== alt || genericListControlText(title) ||
        !materializedHttpUrl(images[0].getAttribute("src") || "")) return false;
    var walker = link.ownerDocument.createTreeWalker(link, NodeFilter.SHOW_TEXT);
    while (walker.nextNode()) {
      if (normalizeText(walker.currentNode.nodeValue || "") && !headings[0].contains(walker.currentNode)) return false;
    }
    return true;
  }

  function linkedImageCardGroup(group) {
    if (!group || !group.parentElement || !linkedImageCardContext(group) || elementVisuallyHidden(group)) return false;
    var label = group.previousElementSibling;
    if (!label || !linkedImageCardContext(label) || elementVisuallyHidden(label)) return false;
    var headings = label.matches("h1, h2, h3, h4") ? [label] : Array.from(label.querySelectorAll("h1, h2, h3, h4"));
    if (!headings.some(function(heading) {
      return !heading.closest("a") && !heading.querySelector("a, button, input") &&
        linkedImageCardContext(heading) && !elementVisuallyHidden(heading) &&
        !!normalizeText(heading.textContent || "") && !genericListControlText(heading.textContent || "");
    })) return false;

    var cards = [];
    for (var child of group.childNodes) {
      if (child.nodeType === 8) continue;
      if (child.nodeType === 3 && !normalizeText(child.nodeValue || "")) continue;
      if (child.nodeType !== 1) return false;
      if (elementVisuallyHidden(child)) continue;
      if (!linkedImageCard(child)) return false;
      cards.push(child);
    }
    return cards.length >= 2;
  }
