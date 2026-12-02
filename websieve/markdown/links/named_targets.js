  function emptyMarkdownNamedTargetHidden(node, root) {
    var visibility = "";
    for (var owner = node; owner && owner.nodeType === Node.ELEMENT_NODE; owner = owner.parentElement) {
      if (owner.hasAttribute("hidden") || owner.hasAttribute("inert")) return true;
      var style = owner.style;
      if (style) {
        if (style.display === "none" || style.contentVisibility === "hidden" ||
            (style.opacity !== "" && Number(style.opacity) === 0)) return true;
        if (!visibility && /^(?:visible|hidden|collapse)$/.test(style.visibility)) visibility = style.visibility;
      }
      if (owner === root) break;
    }
    return visibility === "hidden" || visibility === "collapse";
  }

  function markdownNamedTargetContext(node, root) {
    if (node.namespaceURI !== "http://www.w3.org/1999/xhtml") return false;
    if (node.closest("pre, code, kbd, samp, table, script, style, noscript, template, svg, math, nav, form, button, select, textarea, [role='button' i], [role='tab' i], [role='navigation' i]")) return false;
    return !emptyMarkdownNamedTargetHidden(node, root);
  }

  function emptyMarkdownNamedTarget(node, root) {
    if (node.childNodes.length) return false;
    if (node.nodeName !== "SPAN" && node.nodeName !== "A") return false;
    if (node.nodeName === "A" && node.hasAttribute("href")) return false;
    if (!node.getAttribute("id") && !(node.nodeName === "A" && node.getAttribute("name"))) return false;
    return markdownNamedTargetContext(node, root);
  }

  function markdownNamedAnchorTarget(node, root) {
    return node.nodeName === "A" && (node.getAttribute("id") || node.getAttribute("name")) &&
      markdownNamedTargetContext(node, root);
  }

  function markdownNamedAnchorTargetHtml(node, root) {
    return node && markdownNamedAnchorTarget(node, root) ? emptyMarkdownNamedTargetHtml(node) : "";
  }

  function prepareMarkdownPopulatedSpanTargets(root) {
    var records = new WeakMap();
    var safety = new WeakMap();
    root.querySelectorAll("span[id]").forEach(function(span) {
      if (!markdownPopulatedSpanEligible(span, root, safety)) return;
      records.set(span, span.getAttribute("id"));
    });
    return records;
  }

  function markdownPopulatedSpanRuns(parent, safety) {
    if (safety.has(parent)) return safety.get(parent);
    var result = new WeakSet();
    var run = [];
    var plain = true;
    function finishRun() {
      if (plain) run.forEach(function(node) { result.add(node); });
      run = [];
      plain = true;
    }
    Array.from(parent.childNodes).forEach(function(node) {
      if (node.nodeType === Node.ELEMENT_NODE &&
          /^(?:BR|P|DIV|SECTION|ARTICLE|MAIN|H[1-6]|UL|OL|DL|TABLE|PRE|BLOCKQUOTE|HR|FIGURE|DETAILS|SUMMARY)$/.test(node.nodeName)) {
        finishRun();
        return;
      }
      if (node.nodeType === Node.TEXT_NODE) {
        if (/[\[\]()`\\*_~!&<>]/.test(node.nodeValue)) plain = false;
      } else if (node.nodeType === Node.ELEMENT_NODE && node.nodeName === "SPAN" &&
                 node.namespaceURI === "http://www.w3.org/1999/xhtml" && !node.querySelector(":not(span)")) {
        if (/[\[\]()`\\*_~!&<>]/.test(node.textContent)) plain = false;
      } else {
        plain = false;
      }
      run.push(node);
    });
    finishRun();
    safety.set(parent, result);
    return result;
  }

  function markdownPopulatedSpanStartsList(span) {
    var following = "";
    for (var node = span.nextSibling; node; node = node.nextSibling) {
      if (node.nodeType === Node.ELEMENT_NODE && node.nodeName === "BR") break;
      following += node.textContent || "";
      if (following.length >= 2) break;
    }
    return /^[.)][ \t\r\n]/.test(following);
  }

  function markdownPopulatedSpanEligible(span, root, safety) {
    if (span.namespaceURI !== "http://www.w3.org/1999/xhtml" || !span.getAttribute("id")) return false;
    if (span.childNodes.length !== 1 || span.firstChild.nodeType !== Node.TEXT_NODE ||
        !/^[1-9][0-9]*$/.test(span.firstChild.nodeValue)) return false;
    if (!span.parentElement || !/^(?:DIV|SECTION|ARTICLE|MAIN)$/.test(span.parentElement.nodeName) ||
        span.closest("a, em, i, strong, b, del, s, strike, h1, h2, h3, h4, h5, h6, label")) return false;
    // Raw declarations must not split a Markdown construct or introduce an
    // ordered-list marker at the start of a rendered line.
    if (markdownPopulatedSpanStartsList(span)) return false;
    if (!markdownPopulatedSpanRuns(span.parentElement, safety).has(span)) return false;
    return markdownNamedTargetContext(span, root);
  }

  function markdownPopulatedSpanHtml(node) {
    var identity = node.getAttribute("id").replace(/[^A-Za-z0-9_-]/gu, function(character) {
      return "&#" + character.codePointAt(0) + ";";
    });
    return "<a id=\"" + identity + "\"></a>";
  }

  function prepareMarkdownNamedTargets(root) {
    var headings = Array.from(root.querySelectorAll("h1[id], h2[id], h3[id], h4[id], h5[id], h6[id]"));
    if (root.nodeType === Node.ELEMENT_NODE && /^H[1-6]$/.test(root.nodeName) && root.hasAttribute("id")) {
      headings.unshift(root);
    }
    var records = headings.filter(function(heading) {
      return heading.getAttribute("id") && markdownNamedTargetContext(heading, root);
    }).map(function(heading) { return { node: heading, identity: heading.getAttribute("id") }; });
    var anchors = Array.from(root.querySelectorAll("a[id], a[name]")).filter(function(anchor) {
      return markdownNamedAnchorTarget(anchor, root) && !emptyMarkdownNamedTarget(anchor, root);
    }).map(function(anchor) {
      return { node: anchor, id: anchor.getAttribute("id"), name: anchor.getAttribute("name") };
    });
    var prepared = prepareEmptyMarkdownNamedTargets(root);
    if (!records.length && !anchors.length) return prepared;
    if (!prepared) prepared = { prefix: emptyMarkdownNamedTargetPrefix(root), targets: [] };
    prepared.headings = records;
    prepared.anchors = anchors;
    return prepared;
  }

  function materializeMarkdownHeadingTargets(root, prepared) {
    if (!prepared) return prepared;
    var declarations = [];
    (prepared.headings || []).forEach(function(record) {
      var heading = record.node;
      if (!root.contains(heading) || heading.getAttribute("id") !== record.identity ||
          !markdownNamedTargetContext(heading, root)) return;
      var declaration = heading.ownerDocument.createElement("span");
      declaration.setAttribute("id", record.identity);
      heading.removeAttribute("id");
      // Keep the complete heading line intact and its locator at that boundary.
      if (heading === root) heading.appendChild(declaration);
      else heading.parentNode.insertBefore(declaration, heading);
      declarations.push(declaration);
    });
    delete prepared.headings;
    return protectEmptyMarkdownNamedTargets(root, declarations, prepared);
  }

  function materializeMarkdownAnchorTargets(root, prepared, blockMaterialLinks) {
    if (!prepared) return prepared;
    (prepared.anchors || []).forEach(function(record) {
      var anchor = record.node;
      if (!root.contains(anchor) || anchor.getAttribute("id") !== record.id ||
          anchor.getAttribute("name") !== record.name || !markdownNamedAnchorTarget(anchor, root)) return;
      // Complete HTML link snapshots already retain their own named attributes.
      if (blockMaterialLinks && anchor.hasAttribute(blockMaterialLinks.attribute)) return;
      var declaration = anchor.ownerDocument.createElement("a");
      if (record.id !== null) declaration.setAttribute("id", record.id);
      if (record.name !== null) declaration.setAttribute("name", record.name);
      anchor.removeAttribute("id");
      anchor.removeAttribute("name");
      anchor.parentNode.insertBefore(declaration, anchor);
      protectDeferredMarkdownNamedAnchor(root, declaration, prepared);
    });
    delete prepared.anchors;
    return prepared;
  }

  function protectDeferredMarkdownNamedAnchor(root, node, prepared) {
    if (!prepared.anchorAttribute) {
      var attribute = "data-fetch-util-named-anchor";
      while (root.hasAttribute(attribute) || root.querySelector("[" + attribute + "]")) attribute += "-owned";
      prepared.anchorAttribute = attribute;
    }
    var index = prepared.targets.length;
    prepared.targets.push(emptyMarkdownNamedTargetHtml(node));
    node.removeAttribute("id");
    node.removeAttribute("name");
    node.setAttribute(prepared.anchorAttribute, String(index));
  }

  function addMarkdownNamedAnchorRule(service, prepared) {
    if (!prepared || !prepared.anchorAttribute) return;
    service.addRule("namedAnchorDeclarations", {
      filter: function(node) {
        return node.nodeName === "A" && node.hasAttribute(prepared.anchorAttribute);
      },
      replacement: function(_content, node) {
        var key = node.getAttribute(prepared.anchorAttribute);
        if (!Object.prototype.hasOwnProperty.call(prepared.targets, key)) throw new Error("Missing named anchor declaration");
        // Keep the marker out of DOM text so it cannot change rich-label boundaries.
        return prepared.prefix + key + "END";
      }
    });
  }

  function materializeMarkdownPopulatedSpanTargets(root, records, prepared, initialPrefix) {
    var safety = new WeakMap();
    var candidates = Array.from(root.querySelectorAll("span[id]")).filter(function(span) {
      return records.get(span) === span.getAttribute("id") && markdownPopulatedSpanEligible(span, root, safety);
    });
    if (!candidates.length) return prepared;
    if (!prepared) prepared = { prefix: initialPrefix || emptyMarkdownNamedTargetPrefix(root), targets: [] };
    var attribute = "data-fetch-util-named-span";
    while (root.hasAttribute(attribute) || root.querySelector("[" + attribute + "]")) attribute += "-owned";
    prepared.spanAttribute = attribute;
    candidates.forEach(function(span) {
      var index = prepared.targets.length;
      prepared.targets.push(markdownPopulatedSpanHtml(span));
      if (!prepared.populated) prepared.populated = new Set();
      prepared.populated.add(index);
      span.removeAttribute("id");
      span.setAttribute(attribute, String(index));
    });
    return prepared;
  }

  function addMarkdownNamedSpanRule(service, prepared) {
    if (!prepared || !prepared.spanAttribute) return;
    service.addRule("populatedSpanDeclarations", {
      filter: function(node) {
        return node.nodeName === "SPAN" && node.hasAttribute(prepared.spanAttribute);
      },
      replacement: function(content, node) {
        var key = node.getAttribute(prepared.spanAttribute);
        if (!Object.prototype.hasOwnProperty.call(prepared.targets, key)) throw new Error("Missing populated span declaration");
        // Emit only during conversion, after DOM-dependent classification.
        return prepared.prefix + key + "END" + content;
      }
    });
  }

  function emptyMarkdownNamedTargetHtml(node) {
    var tag = node.nodeName.toLowerCase();
    var attributes = Array.from(node.attributes).filter(function(attribute) {
      return attribute.name === "id" || (tag === "a" && attribute.name === "name");
    }).map(function(attribute) {
      // Encode syntax and whitespace, retaining the exact parsed identity without
      // exposing attribute values to later prose or Markdown cleanup patterns.
      var value = attribute.value.replace(/[^A-Za-z0-9_-]/gu, function(character) {
        return "&#" + character.codePointAt(0) + ";";
      });
      return " " + attribute.name + "=\"" + value + "\"";
    }).join("");
    return "<" + tag + attributes + "></" + tag + ">";
  }

  function emptyMarkdownNamedTargetPrefix(root) {
    var prefix = "FETCHUTILNAMEDTARGET";
    var html = root.innerHTML;
    var text = root.textContent;
    while (html.indexOf(prefix) !== -1 || text.indexOf(prefix) !== -1) prefix += "OWNED";
    return prefix;
  }

  function protectEmptyMarkdownNamedTargets(root, candidates, prepared) {
    if (!candidates.length) return prepared || null;
    if (!prepared) prepared = { prefix: emptyMarkdownNamedTargetPrefix(root), targets: [] };
    candidates.forEach(function(node) {
      var declaration = emptyMarkdownNamedTargetHtml(node);
      var index = prepared.targets.length;
      prepared.targets.push(declaration);
      node.replaceWith(root.ownerDocument.createTextNode(prepared.prefix + index + "END"));
    });
    return prepared;
  }

  function prepareEmptyMarkdownNamedTargets(root) {
    var candidates = Array.from(root.querySelectorAll("span[id], a[id], a[name]")).filter(function(node) {
      return emptyMarkdownNamedTarget(node, root);
    });
    return protectEmptyMarkdownNamedTargets(root, candidates, null);
  }

  function restoreEmptyMarkdownNamedTargets(markdown, prepared, populatedTargetCollector) {
    if (!prepared) return markdown;
    var offset = 0;
    return markdown.replace(new RegExp(prepared.prefix + "([0-9]+)END", "g"), function(match, key, index) {
      if (!Object.prototype.hasOwnProperty.call(prepared.targets, key)) throw new Error("Missing named target declaration");
      if (populatedTargetCollector && prepared.populated && prepared.populated.has(Number(key))) {
        populatedTargetCollector.push({ offset: index - offset, declaration: prepared.targets[key] });
        offset += match.length;
        return "";
      }
      offset += match.length - prepared.targets[key].length;
      return prepared.targets[key];
    });
  }
