  function sourceOwnedListVisibleMaterial(root) {
    var copy = root.cloneNode(true);
    copy.querySelectorAll("[hidden], [inert], script, style, template, noscript, " +
      inactiveListPanelSelector()).forEach(function(node) {
      node.remove();
    });
    copy.querySelectorAll("details:not([open])").forEach(function(details) {
      var summary = Array.from(details.children).find(function(child) {
        return child.localName === "summary";
      });
      Array.from(details.childNodes).forEach(function(child) {
        if (child !== summary) child.remove();
      });
    });
    return copy;
  }

  function sourceOwnedListMaterialTokens(node, cache) {
    if (cache.has(node)) return cache.get(node);
    var tokens = [];
    var walker = node.ownerDocument.createTreeWalker(node, NodeFilter.SHOW_TEXT);
    while (walker.nextNode()) {
      var pieces = walker.currentNode.nodeValue.match(/[\p{L}\p{M}\p{N}]+|[^\s\p{L}\p{M}\p{N}]/gu) || [];
      pieces.forEach(function(piece) { tokens.push(piece); });
    }
    cache.set(node, tokens);
    return tokens;
  }

  function sourceOwnedListSequenceIncluded(needed, available, same) {
    var next = 0;
    for (var index = 0; index < available.length && next < needed.length; index += 1) {
      if (same(needed[next], available[index])) next += 1;
    }
    return next === needed.length;
  }

  function sourceOwnedListTextIncluded(needed, available, cache) {
    return sourceOwnedListSequenceIncluded(sourceOwnedListMaterialTokens(needed, cache.text),
      sourceOwnedListMaterialTokens(available, cache.text), function(left, right) { return left === right; });
  }

  function sourceOwnedListHeadingsIncluded(needed, available, cache) {
    var selector = "h1, h2, h3, h4, h5, h6";
    return sourceOwnedListSequenceIncluded(Array.from(needed.querySelectorAll(selector)),
      Array.from(available.querySelectorAll(selector)), function(left, right) {
        return left.localName === right.localName &&
          sourceOwnedListTextIncluded(left, right, cache) && sourceOwnedListMediaIncluded(left, right, cache) &&
          sourceOwnedListHeadingLinksIncluded(left, right, cache);
      });
  }

  function sourceOwnedListMedia(node, cache) {
    if (cache.has(node)) return cache.get(node);
    var items = Array.from(node.querySelectorAll("img[src], video[src], video[poster], audio[src], iframe[src]")).flatMap(function(media) {
      return ["src", "poster"].filter(function(attribute) {
        return media.hasAttribute(attribute);
      }).map(function(attribute) {
        return {
          kind: media.localName,
          attribute: attribute,
          url: absoluteUrl(media.getAttribute(attribute)),
          label: normalizeText(media.getAttribute("alt") || "")
        };
      });
    });
    cache.set(node, items);
    return items;
  }

  function sourceOwnedListMediaIncluded(needed, available, cache) {
    return sourceOwnedListSequenceIncluded(sourceOwnedListMedia(needed, cache.media),
      sourceOwnedListMedia(available, cache.media),
      function(left, right) {
        return left.kind === right.kind && left.attribute === right.attribute && left.url === right.url &&
          (!left.label || right.label === left.label);
      });
  }

  function sourceOwnedListLinks(node) {
    return Array.from(node.querySelectorAll("a[href]")).map(function(link) {
      return { node: link, url: materializedHttpUrl(link.getAttribute("href")) };
    }).filter(function(link) { return !!link.url; });
  }

  function sourceOwnedListLinksIncluded(needed, available, cache) {
    return sourceOwnedListSequenceIncluded(sourceOwnedListLinks(needed), sourceOwnedListLinks(available),
      function(left, right) {
        return left.url === right.url && sourceOwnedListTextIncluded(left.node, right.node, cache) &&
          sourceOwnedListMediaIncluded(left.node, right.node, cache);
      });
  }

  function sourceOwnedListHeadingLinks(heading) {
    var links = sourceOwnedListLinks(heading);
    var wrapper = heading.closest("a[href]");
    var url = wrapper && materializedHttpUrl(wrapper.getAttribute("href"));
    if (url) links.unshift({ node: heading, url: url });
    return links;
  }

  function sourceOwnedListHeadingLinksIncluded(needed, available, cache) {
    return sourceOwnedListSequenceIncluded(sourceOwnedListHeadingLinks(needed),
      sourceOwnedListHeadingLinks(available), function(left, right) {
        return left.url === right.url && sourceOwnedListTextIncluded(left.node, right.node, cache) &&
          sourceOwnedListMediaIncluded(left.node, right.node, cache);
      });
  }

  function sourceOwnedPhysicalSectionsListLoss(content, candidate) {
    if (!content || !content.sourceOwnedPhysicalSections || !candidate || candidate.contentType !== "list") return false;
    var root = document.createElement("div");
    root.innerHTML = sanitizedHtml(content.html || "");
    var listRoot = document.createElement("div");
    listRoot.innerHTML = sanitizedHtml(candidate.html || "");
    var articleMaterial = sourceOwnedListVisibleMaterial(root);
    var listMaterial = sourceOwnedListVisibleMaterial(listRoot);
    var cache = { text: new WeakMap(), media: new WeakMap() };
    return !sourceOwnedListTextIncluded(articleMaterial, listMaterial, cache) ||
      !sourceOwnedListHeadingsIncluded(articleMaterial, listMaterial, cache) ||
      !sourceOwnedListMediaIncluded(articleMaterial, listMaterial, cache) ||
      !sourceOwnedListLinksIncluded(articleMaterial, listMaterial, cache);
  }
