  function listDescriptionListInterface(node) {
    var interfaces = "nav, header, footer, aside, menu, form, button, input, select, textarea, option, dialog, " +
      "script, style, template, iframe, [role='navigation'], [role='menu'], [role='menubar'], " +
      "[role='menuitem'], [role='menuitemcheckbox'], [role='menuitemradio'], [role='toolbar'], " +
      "[role='banner'], [role='contentinfo'], [role='button'], [role='tab'], [role='tablist'], " +
      "[role='tabpanel'], [role='dialog'], [role='alertdialog'], [role='checkbox'], [role='radio'], " +
      "[role='switch'], [role='listbox'], [role='option'], [role='combobox'], [role='tree'], " +
      "[role='treeitem'], [role='textbox'], [role='searchbox'], [role='slider'], [role='spinbutton'], " +
      "[role='scrollbar'], [role='tooltip'], [contenteditable]:not([contenteditable='false']), " +
      "[tabindex], [aria-controls], [aria-haspopup], [aria-expanded], [aria-modal='true']";
    if (node.closest(interfaces)) return true;
    for (var current = node; current; current = current.parentElement) {
      // The existing clone map preserves this exact negative source witness after sanitization.
      if (listImageCollectionEventOwners.has(current) || Array.from(current.attributes || []).some(function(attribute) {
        return /^on/i.test(attribute.name);
      })) return true;
      if (current.matches("main, [role='main']")) break;
    }
    return false;
  }

  function listShortDataDescription(node, root, items) {
    if (items && items.length || node.tagName !== "P" ||
        !node.parentElement || node.parentElement.tagName !== "LI" ||
        !node.parentElement.parentElement || !node.parentElement.parentElement.matches("ol, ul") ||
        listDescriptionListInterface(node)) return false;
    var link = node.querySelectorAll("a[href]");
    if (link.length !== 1 || !materializedHttpUrl(link[0].getAttribute("href")) ||
        !normalizeText(link[0].textContent) || listCardNodeHidden(link[0]) ||
        listDescriptionListInterface(link[0])) return false;
    var data = node.cloneNode(true);
    data.querySelectorAll("a, button").forEach(function(element) { element.remove(); });
    if (!/\d/.test(normalizeText(data.textContent))) return false;
    if (node.querySelector("input, select, textarea, [role='button'], [aria-controls], [aria-expanded]")) return false;
    var list = node.parentElement.parentElement;
    while (list.parentElement && list.parentElement.tagName === "LI" &&
        list.parentElement.parentElement && list.parentElement.parentElement.matches("ol, ul")) {
      list = list.parentElement.parentElement;
    }
    return root.contains(list) && list.querySelectorAll("li > p a[href]").length >= 2;
  }

  function completeListDescriptionList(list) {
    function visit(node) {
      if (node.nodeType === 3 || node.nodeType === 8) return true;
      if (node.nodeType !== 1) return false;
      if (listCardNodeHidden(node) || listNodeWithinClosedDisclosure(node)) return true;
      if (node.namespaceURI !== "http://www.w3.org/1999/xhtml" || listDescriptionListInterface(node)) return false;
      if (!node.matches("ol, ul, li, p, div, span, br, strong, b, em, i, u, s, del, small, sub, sup, " +
          "abbr, mark, q, cite, time, data, code, pre, kbd, samp, a, img, h1, h2, h3, h4, h5, h6")) return false;
      if (node.matches("a[href]") && !materializedHttpUrl(node.getAttribute("href"))) return false;
      if (node.matches("img") && !materializedHttpUrl(node.getAttribute("src") || "")) return false;
      if (node.matches("li") && (!node.parentElement || !node.parentElement.matches("ol, ul"))) return false;
      if (node.matches("ol, ul")) {
        var items = Array.from(node.childNodes).filter(function(child) {
          return child.nodeType !== 8 && !(child.nodeType === 3 && !normalizeText(child.nodeValue)) &&
            !(child.nodeType === 1 && listCardNodeHidden(child));
        });
        if (!items.length || items.some(function(item) { return item.nodeType !== 1 || item.tagName !== "LI"; })) return false;
      }
      return Array.from(node.childNodes).every(visit);
    }
    return visit(list);
  }

  function listDescriptionListParts(root, items) {
    if (!items || !items.length) return [];
    var lists = Array.from(root.querySelectorAll("ol, ul"));
    if (root.matches("ol, ul")) lists.unshift(root);
    return lists.filter(function(list) {
      var ownedByMain = !!list.closest("main, [role='main']");
      var bodyWithoutMain = root.tagName === "BODY" && !root.querySelector("main, [role='main']");
      if ((!ownedByMain && !bodyWithoutMain) || listCardNodeHidden(list) || listNodeWithinClosedDisclosure(list) ||
          list.closest("a, table, pre, code, kbd, samp") || listDescriptionListInterface(list)) return false;
      if (list.parentElement && list.parentElement.closest("ol, ul")) return false;
      if (items.some(function(item) {
        return [item.card, item.contentCard, item.sourceNode].some(function(owner) {
          return owner && (owner.contains(list) || list.contains(owner));
        });
      })) return false;
      return completeListDescriptionList(list);
    }).map(function(list) {
      var sourceClones = new Map();
      var clone = visibilityPrunedClone(list, document, sourceClones);
      restorePrunedNamedCodeTargets(list, sourceClones);
      if (!normalizeText(clone.textContent)) return null;
      var markdown = markdownFor(clone.outerHTML).trim();
      return markdown ? { node: list, markdown: markdown, descriptiveList: true } : null;
    }).filter(Boolean);
  }

  function listCompleteListRecordParts(root, items) {
    if (!items || !items.length) return [];
    return Array.from(root.querySelectorAll("div, article, section")).filter(function(owner) {
      if (listCardNodeHidden(owner) || listNodeWithinClosedDisclosure(owner) ||
          listDescriptionListInterface(owner)) return false;
      var children = Array.from(owner.children).filter(function(child) { return !listCardNodeHidden(child); });
      if (children.length < 3 || !children[0].matches("p") || !normalizeText(children[0].textContent) ||
          children[0].querySelector("a, button, input")) return false;
      var listIndex = children.findIndex(function(child) { return child.matches("ul, ol"); });
      if (listIndex < 1 || listIndex !== children.length - 2) return false;
      var action = children[children.length - 1];
      var links = action.querySelectorAll("a[href]");
      if (!action.matches("p") || links.length !== 1 || !normalizeText(links[0].textContent) ||
          !materializedHttpUrl(links[0].getAttribute("href")) || listDescriptionListInterface(action) ||
          !Array.from(children[0].childNodes).every(listDescriptionLeadInline) ||
          !Array.from(action.childNodes).every(listDescriptionLeadInline) ||
          !completeListDescriptionList(children[listIndex])) return false;
      if (items.some(function(item) {
        if (!(item.sourceOrderedRepeatedRecord || item.sourceOrderedStructuredCard || item.sourceOrderedHeadingCard)) return false;
        return [item.card, item.contentCard, item.sourceNode].some(function(node) {
          return node && node !== owner && node.contains(owner);
        });
      })) return false;
      return children.slice(1, listIndex).every(function(child) {
        return child.matches("p") && child.querySelector("img") &&
          Array.from(child.children).every(function(image) {
            return image.matches("img") && !listDescriptionListInterface(image) &&
              !!materializedHttpUrl(image.getAttribute("src") || "");
          });
      });
    }).map(function(owner) {
      var clone = visibilityPrunedClone(owner, document);
      var markdown = markdownFor(listHtmlWithoutUnsafeDestinations(clone)).trim();
      return markdown ? { node: owner, markdown: markdown, completeListRecord: true } : null;
    }).filter(Boolean);
  }
