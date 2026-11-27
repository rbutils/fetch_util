  function escapeRegex(text) {
    return String(text || "").replace(/[.*+?^${}()|[\]\\]/g, "\\$&");
  }

  function cleanCodeText(text, preserveBoundaryLines) {
    var normalized = String(text || "").replace(/\r\n?/g, "\n");
    return preserveBoundaryLines ? normalized : normalized.replace(/^\n+|\n+$/g, "");
  }

  function fencedCodeBlock(language, text) {
    var backtickRuns = String(text).match(/`+/g) || [];
    var fenceLength = backtickRuns.reduce(function(length, run) {
      return Math.max(length, run.length + 1);
    }, 3);
    var fence = "`".repeat(fenceLength);
    var closingSeparator = /\n$/.test(text) ? "" : "\n";
    return "\n\n" + fence + language + "\n" + text + closingSeparator + fence + "\n\n";
  }

  function guessCodeLanguage(node) {
    var signature = normalizeText([
      node && node.className,
      node && node.getAttribute && node.getAttribute("data-language"),
      node && node.getAttribute && node.getAttribute("data-testid"),
      node && node.parentElement && node.parentElement.className
    ].join(" ")).toLowerCase();

    if (/python|pycon/.test(signature)) return "python";
    if (/javascript|js\b/.test(signature)) return "javascript";
    if (/typescript|tsx|ts\b/.test(signature)) return "typescript";
    if (/json/.test(signature)) return "json";
    if (/yaml|yml/.test(signature)) return "yaml";
    if (/bash|shell|sh\b|curl/.test(signature)) return "bash";
    return "";
  }

  // Reconstruct JSON text from ReDoc's interactive DOM tree.
  // ReDoc renders JSON samples as nested <ul class="obj/array collapsible"><li>
  // with <span class="property token string">"key"</span> and value spans.
  // innerText on these produces garbled output; we walk the tree to rebuild valid JSON.
  function reconstructRedocJson(node) {
    var parts = [];
    function walk(el) {
      var children = el.childNodes;
      for (var i = 0; i < children.length; i++) {
        var child = children[i];
        if (child.nodeType === 3) { // text node
          var t = child.textContent;
          if (t && !/^\s*$/.test(t)) parts.push(t);
        } else if (child.nodeType === 1) { // element
          var tag = child.nodeName;
          var cls = child.className || "";
          // Skip collapsers, ellipsis placeholders, and buttons
          if (tag === "BUTTON") continue;
          if (/\bellipsis\b/.test(cls)) continue;
          // Span tokens: emit their text
          if (tag === "SPAN") {
            var st = child.textContent;
            if (st && !/^\s*$/.test(st)) parts.push(st);
            continue;
          }
          // Recurse into ul, li, div, code
          walk(child);
        }
      }
    }
    walk(node);
    // Join and try to parse/reformat as JSON
    var raw = parts.join("").replace(/,(\s*[}\]])/g, "$1");
    try {
      var parsed = JSON.parse(raw);
      return JSON.stringify(parsed, null, 2);
    } catch (e) {
      // Fallback: clean up whitespace and return as-is
      return raw.replace(/\s+/g, " ").trim();
    }
  }

  // Convert ReDoc JSON DOM trees into <pre><code> blocks in-place.
  // Must be called BEFORE removing response tab containers, and BEFORE Turndown.
  function normalizeRedocJsonBlocks(root) {
    root.querySelectorAll("div.redoc-json, div[class*='redoc-json']").forEach(function(el) {
      var text = reconstructRedocJson(el);
      if (!text) return;
      var replacement = document.createElement("pre");
      var code = document.createElement("code");
      code.setAttribute("data-language", "json");
      code.textContent = text;
      replacement.appendChild(code);
      el.replaceWith(replacement);
    });
  }

  function normalizeCodeBlocks(root) {
    normalizeCodeSurfaces(root);
    removeNodesByText(root, "button, a, span, div", /^(copy|copy to clipboard)$/i);
    root.querySelectorAll("button.copybutton, [aria-label*='copy' i], [title*='copy to clipboard' i]").forEach(function(el) {
      el.remove();
    });

    // Strip <font> tags everywhere (e.g., FastAPI/MkDocs terminal output coloring)
    // Also strip styled spans inside code/pre blocks that carry syntax highlighting
    root.querySelectorAll("font").forEach(function(el) {
      el.replaceWith(document.createTextNode(el.textContent));
    });
    root.querySelectorAll("pre span[style], code span[style]").forEach(function(el) {
      el.replaceWith(document.createTextNode(el.textContent));
    });

    root.querySelectorAll("div.highlight, div[class*='CodeBlock'], div[class*='codeBlock'], div[class*='code-sample'], div[class*='CodeSample'], div[class*='snippet'], div.redoc-json, div[class*='redoc-json']").forEach(function(el) {
      if (el.querySelector("pre")) return;
      var text = cleanCodeText(el.innerText || el.textContent);
      if (!text) return;

      if (!/^(curl\b|[{[]|>>>|\$\s|GET\b|POST\b|PUT\b|PATCH\b|DELETE\b|HTTP\/|<\w)/m.test(text)) return;

      var replacement = document.createElement("pre");
      var language = guessCodeLanguage(el);
      if (!language && (el.matches(".redoc-json, [class*='redoc-json']") || /^[\[{]/.test(text))) language = "json";
      replacement.appendChild(normalizedCodeElement(text, language, el));
      el.replaceWith(replacement);
    });

    root.querySelectorAll("pre").forEach(function(pre) {
      var code = pre.querySelector("code") || document.createElement("code");
      var language = code.getAttribute("data-language") || guessCodeLanguage(code) || guessCodeLanguage(pre);
      var highlight = pre.parentElement;
      if (!language && highlight && highlight.classList.contains("highlight")) {
        var wrapper = highlight.parentElement;
        var languageClass = wrapper && Array.prototype.find.call(wrapper.classList, function(name) {
          return /^highlight-[a-z0-9_+-]+$/i.test(name);
        });
        if (languageClass) language = guessCodeLanguage({ className: languageClass });
      }
      var replacement = normalizedCodeElement(code.textContent || pre.textContent, language, code.parentNode ? code : pre, true);
      pre.replaceChildren(replacement);
    });
  }

  function unwrapWrapperDivs(root) {
    var BLOCK_TAGS = /^(P|H[1-6]|UL|OL|LI|TABLE|PRE|BLOCKQUOTE|HR|DL|FIGURE|DETAILS|SUMMARY|ARTICLE|SECTION|HEADER|FOOTER|NAV|ASIDE|MAIN|FORM|FIELDSET)$/;
    var changed = true;
    while (changed) {
      changed = false;
      root.querySelectorAll("div").forEach(function(div) {
        if (!div.parentNode) return;
        var hasBlockChild = false;
        var blockChildrenOnly = true;
        for (var i = 0; i < div.childNodes.length; i++) {
          var child = div.childNodes[i];
          if (child.nodeType === 1 && (BLOCK_TAGS.test(child.nodeName) || child.nodeName === "DIV")) {
            hasBlockChild = true;
          } else if (child.nodeType !== 3 || normalizeText(child.nodeValue)) {
            blockChildrenOnly = false;
          }
        }
        // Mixed block/inline content belongs to this physical block. Removing
        // its wrapper would join its inline runs to neighbouring source blocks.
        if (hasBlockChild && blockChildrenOnly) {
          while (div.firstChild) div.parentNode.insertBefore(div.firstChild, div);
          div.remove();
          changed = true;
        }
      });
    }
  }
