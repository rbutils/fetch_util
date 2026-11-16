  function codeSurfaceExcluded(node) {
    return node.nodeType === 1 && node.matches("button, [role='button' i], script, style, template, [hidden], [aria-hidden='true']");
  }

  function codeSurfaceBlockLines(node) {
    var children = Array.prototype.filter.call(node.childNodes, function(child) {
      return !codeSurfaceExcluded(child);
    });
    var blockLines = children.filter(function(child) {
      return child.nodeType === 1 && child.matches("div, p, li, span[data-selectable-paragraph]");
    });
    if (blockLines.length && children.every(function(child) {
      return blockLines.indexOf(child) >= 0 || child.nodeType === 3 && !child.textContent.trim();
    })) {
      return blockLines;
    }
    return null;
  }

  function codeSurfaceBoundaryText(lines, trailing) {
    var line = lines[trailing ? lines.length - 1 : 0];
    var sibling = trailing ? line.nextSibling : line.previousSibling;
    var text = "";
    while (sibling) {
      if (sibling.nodeType === 3) {
        text = trailing ? text + sibling.textContent : sibling.textContent + text;
      }
      sibling = trailing ? sibling.nextSibling : sibling.previousSibling;
    }
    return text;
  }

  function codeSurfaceText(node, preserveBoundaryLines) {
    if (node.nodeType === 3) return node.textContent;
    if (node.nodeType !== 1) return "";
    if (codeSurfaceExcluded(node)) return "";
    if (node.matches("br")) return "\n";
    preserveBoundaryLines = preserveBoundaryLines === true || node.matches("pre");

    var blockLines = codeSurfaceBlockLines(node);
    var children = blockLines || node.childNodes;
    var text = Array.prototype.map.call(children, function(child) {
      return codeSurfaceText(child, preserveBoundaryLines);
    }).join(blockLines ? "\n" : "");
    if (blockLines && preserveBoundaryLines) {
      text = codeSurfaceBoundaryText(blockLines, false) + text + codeSurfaceBoundaryText(blockLines, true);
    }
    return text;
  }

  function normalizedCodeElement(text, language, source, preserveBoundaryLines) {
    var code = document.createElement("code");
    appendNamedCodeTargets(code, cleanCodeText(text, preserveBoundaryLines), source, preserveBoundaryLines);
    if (language) code.setAttribute("data-language", language);
    return code;
  }

  function normalizeCodeSurfaces(root) {
    root.querySelectorAll("tt").forEach(function(node) {
      node.replaceWith(normalizedCodeElement(codeSurfaceText(node), "", node));
    });

    // Editors render each materialized line separately. Measurements, cursors and
    // hidden source buffers are not additional examples or missing viewport lines.
    root.querySelectorAll(".CodeMirror .CodeMirror-measure, .CodeMirror .CodeMirror-gutters, .CodeMirror .CodeMirror-cursors").forEach(function(node) {
      node.remove();
    });
    root.querySelectorAll(".CodeMirror-code, .cm-editor .cm-content").forEach(function(editor) {
      var selector = editor.matches(".CodeMirror-code") ? "pre.CodeMirror-line" : ".cm-line";
      var authoredLines = editor.querySelectorAll(selector);
      if (!authoredLines.length) return;

      var lines = Array.prototype.filter.call(authoredLines, function(line) {
        for (var ancestor = line; ancestor; ancestor = ancestor.parentElement) {
          if (codeSurfaceExcluded(ancestor)) return false;
        }
        return true;
      });
      var pre = document.createElement("pre");
      var text = lines.map(function(line) { return codeSurfaceText(line, true); }).join("\n");
      pre.appendChild(normalizedCodeElement(text, guessCodeLanguage(editor), lines, true));
      editor.replaceChildren(pre);
    });

    var examples = root.matches && root.matches("pre") ? [root] : Array.prototype.slice.call(root.querySelectorAll("pre"));
    examples.forEach(function(pre) {
      var code = pre.querySelector("code");
      var language = code && code.getAttribute("data-language") || guessCodeLanguage(code) || guessCodeLanguage(pre);
      pre.replaceChildren(normalizedCodeElement(codeSurfaceText(pre), language, pre, true));
    });
    return root;
  }
