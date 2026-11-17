  function readabilityNestedHeadingMetadataRecord(source, clone, root, sourceClones) {
    if (!source || source.localName !== "div" || !clone || clone.localName !== "div" || !root.contains(clone) ||
        source.closest(readabilityCardSelectionExcluded() + ", [inert], [aria-hidden='true']") ||
        elementVisuallyHidden(source) || linkedButtonInsideClosedBody(source)) return null;
    var owner = source.closest("article, main, [role='main']");
    var mappedOwner = owner && sourceClones.get(owner);
    if (!mappedOwner || !root.contains(mappedOwner) || !mappedOwner.contains(clone)) return null;
    if (Array.from(source.childNodes).some(function(node) {
      return node.nodeType === Node.TEXT_NODE && !!normalizeText(node.nodeValue);
    })) return null;
    var children = Array.from(source.children).filter(function(child) { return !elementVisuallyHidden(child); });
    if (children.length !== 2 || clone.children.length !== 2 ||
        !/^h[2-6]$/.test(children[0].localName) || children[1].localName !== "div") return null;
    var heading = children[0];
    var metadata = children[1];
    var mappedHeading = sourceClones.get(heading);
    var mappedMetadata = sourceClones.get(metadata);
    if (!mappedHeading || !mappedMetadata || mappedHeading.parentElement !== clone || mappedMetadata.parentElement !== clone ||
        linkedButtonInsideClosedBody(heading) || elementVisuallyHidden(heading)) return null;
    var links = Array.from(heading.querySelectorAll("a[href]"));
    if (links.length !== 1 || heading.querySelector("button, input, select, textarea, form, pre, code, kbd, samp") ||
        elementVisuallyHidden(links[0]) || linkedButtonInsideClosedBody(links[0]) ||
        normalizeText(heading.textContent) !== normalizeText(links[0].textContent)) return null;
    var link = links[0];
    var mappedLink = sourceClones.get(link);
    var title = normalizeText(link.textContent);
    var href = link.getAttribute("href") || "";
    var destination = materializedHttpUrl(href);
    if (!title || genericListControlText(title) || !href.trim() || href.trim().charAt(0) === "#" ||
        !destination || !mappedLink || !mappedHeading.contains(mappedLink) ||
        normalizeText(mappedHeading.textContent) !== title || materializedHttpUrl(mappedLink.getAttribute("href")) !== destination) return null;
    var target = new URL(destination);
    var current = new URL(location.href);
    target.hash = "";
    current.hash = "";
    if (target.href === current.href || linkedNarrativeRouteKind(target.pathname) !== "ordinary") return null;
    if (metadata.querySelector("a, button, input, select, textarea, form, details, pre, code, kbd, samp, " +
        "img, picture, svg, video, audio, iframe, object, embed, script, style")) return null;
    if (Array.from(metadata.childNodes).some(function(node) {
      return node.nodeType === Node.TEXT_NODE && !!normalizeText(node.nodeValue);
    })) return null;
    var visible = Array.from(metadata.children).filter(function(child) { return !elementVisuallyHidden(child); });
    var mapped = Array.from(mappedMetadata.children);
    if (!visible.length || visible.length !== mapped.length ||
        !visible.some(function(child) { return child.getAttribute("aria-hidden") === "true"; })) return null;
    var valid = visible.every(function(child, index) {
      var copy = sourceClones.get(child);
      if (copy !== mapped[index] || linkedButtonInsideClosedBody(child)) return false;
      // Compare the retained physical text nodes, not descendants the visibility
      // clone has correctly pruned from this otherwise visible metadata child.
      var text = "";
      var walker = document.createTreeWalker(child, NodeFilter.SHOW_TEXT);
      while (walker.nextNode()) {
        var original = walker.currentNode;
        var retained = sourceClones.get(original);
        if (retained && copy.contains(retained)) text += original.nodeValue;
      }
      return text === copy.textContent;
    });
    if (!valid || !normalizeText(mappedMetadata.textContent)) return null;
    return { clone: clone, snapshot: clone.outerHTML };
  }

  function preserveReadabilityNestedHeadingMetadata(reader, root, sourceClones) {
    var records = [];
    sourceClones.forEach(function(clone, source) {
      var record = readabilityNestedHeadingMetadataRecord(source, clone, root, sourceClones);
      if (record) records.push(record);
    });
    if (!records.length) return;
    var attribute = "data-fetchutil-reader-linked-metadata";
    while (root.querySelector("[" + attribute + "]")) attribute += "-owned";
    var originals = new Map();
    records.forEach(function(record) {
      var identity = String(originals.size);
      record.clone.setAttribute(attribute, identity);
      originals.set(identity, record);
    });
    function matchingRecord(node) {
      var copy = node.cloneNode(true);
      copy.removeAttribute(attribute);
      return originals.get(node.getAttribute(attribute)).snapshot === copy.outerHTML;
    }
    function removeMarkers(root) {
      root.querySelectorAll("[" + attribute + "]").forEach(function(node) {
        var key = node.getAttribute(attribute);
        if (originals.has(key)) node.removeAttribute(attribute);
      });
    }
    var grabArticle = reader._grabArticle;
    reader._grabArticle = function(page) {
      var probablyVisible = this._isProbablyVisible;
      var setNodeTag = this._setNodeTag;
      var cleanConditionally = this._cleanConditionally;
      var active = new WeakSet();
      var blocks = new WeakSet();
      var reader = this;
      function activate(node) {
        var key = node.getAttribute(attribute);
        if (!originals.has(key) || !matchingRecord(node) || !node.children[1]) return false;
        blocks.add(node);
        node.children[1].querySelectorAll("div").forEach(function(child) { blocks.add(child); });
        blocks.add(node.children[1]);
        node.children[1].querySelectorAll("[aria-hidden='true']").forEach(function(child) {
          active.add(child);
        });
        return true;
      }
      function activateInitial(current) {
        var nodes = Array.from(current.querySelectorAll("[" + attribute + "]"));
        var counts = new Map();
        nodes.forEach(function(node) {
          var key = node.getAttribute(attribute);
          counts.set(key, (counts.get(key) || 0) + 1);
        });
        nodes.forEach(function(node) {
          var key = node.getAttribute(attribute);
          var original = originals.get(key);
          if (original && node === original.clone && counts.get(key) === 1) activate(node);
        });
      }
      this._isProbablyVisible = function(node) {
        if (node.hasAttribute(attribute) && !blocks.has(node)) {
          var key = node.getAttribute(attribute);
          var candidates = Array.from(this._doc.querySelectorAll("[" + attribute + "]")).filter(function(candidate) {
            return candidate.getAttribute(attribute) === key;
          });
          if (candidates.length === 1 && candidates[0] === node) activate(node);
        }
        if (active.has(node) && node.getAttribute("aria-hidden") === "true") {
          node.removeAttribute("aria-hidden");
          try {
            return probablyVisible.call(this, node);
          } finally {
            node.setAttribute("aria-hidden", "true");
          }
        }
        return probablyVisible.call(this, node);
      };
      this._setNodeTag = function(node, tag) {
        if (tag === "P" && blocks.has(node)) return node;
        var replacement = setNodeTag.apply(this, arguments);
        if (blocks.has(node)) blocks.add(replacement);
        return replacement;
      };
      function wrapsOnlyProtectedRecords(node) {
        var pending = [node];
        var found = false;
        while (pending.length) {
          var part = pending.pop();
          if (blocks.has(part)) {
            found = true;
            continue;
          }
          if (part.nodeType === Node.TEXT_NODE) {
            if (normalizeText(part.nodeValue)) return false;
          } else if (part.nodeType === Node.ELEMENT_NODE) {
            if (!/^(div|p|span|img|picture|source)$/.test(part.localName)) return false;
            Array.prototype.push.apply(pending, part.childNodes);
          }
        }
        return found;
      }
      function rescueProtectedDescendants(node) {
        // Do not rescue an arbitrary rejected container. Only lift content from
        // neutral wrappers whose remaining children are protected records,
        // text/image scaffolding, or plain heading-and-paragraph prose.
        var found = false;
        var pending = [node];
        while (pending.length) {
          var part = pending.pop();
          if (blocks.has(part)) {
            found = true;
            continue;
          }
          if (part.nodeType === Node.TEXT_NODE) {
            if (normalizeText(part.nodeValue) &&
                (!part.parentElement || !/^(p|h[2-6])$/.test(part.parentElement.localName))) return false;
            continue;
          }
          if (part.nodeType !== Node.ELEMENT_NODE) continue;
          if (!/^(div|p|span|img|picture|source|h[2-6])$/.test(part.localName) ||
              part.hasAttribute("hidden") || part.hasAttribute("inert") ||
              part.getAttribute("aria-hidden") === "true" ||
              (part.hasAttribute("role") && !/^(presentation|none)$/i.test(part.getAttribute("role"))) ||
              part.hasAttribute("contenteditable")) return false;
          Array.prototype.push.apply(pending, part.childNodes);
        }
        if (!found || !node.parentNode) return false;
        while (node.firstChild) node.parentNode.insertBefore(node.firstChild, node);
        return true;
      }
      this._cleanConditionally = function(current, tag) {
        var removeNodes = reader._removeNodes;
        reader._removeNodes = function(nodes, filter) {
          return removeNodes.call(this, nodes, function(node, index, list) {
            if (blocks.has(node) || wrapsOnlyProtectedRecords(node)) return false;
            var remove = !filter || filter.call(this, node, index, list);
            if (remove && tag === "div") rescueProtectedDescendants(node);
            return remove;
          });
        };
        try {
          return cleanConditionally.call(this, current, tag);
        } finally {
          reader._removeNodes = removeNodes;
        }
      };
      try {
        activateInitial(this._doc);
        return grabArticle.apply(this, arguments);
      } finally {
        this._isProbablyVisible = probablyVisible;
        this._setNodeTag = setNodeTag;
        this._cleanConditionally = cleanConditionally;
      }
    };
    return { attribute: attribute, originals: originals, removeMarkers: removeMarkers };
  }

  function stripReadabilityNestedHeadingMetadataMarkers(html, context) {
    if (!context) return html;
    var template = document.createElement("template");
    template.innerHTML = html;
    context.removeMarkers(template.content);
    return template.innerHTML;
  }
