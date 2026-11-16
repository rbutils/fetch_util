  function namedCodeTargetSurface(source, preserveReferences, preserveBoundaryLines) {
    var chunks = [], targets = [], bindings = [], references = [], length = 0;
    function append(text) {
      chunks.push(text);
      length += text.length;
    }
    function walk(node) {
      if (node.nodeType === 3) { append(node.textContent); return; }
      if (node.nodeType !== 1) return;
      if (codeSurfaceExcluded(node)) return;
      if (node.matches("br")) { append("\n"); return; }
      var emptyTarget = node.matches("a[id], a[name]") && !node.textContent && !node.children.length &&
        (node.getAttribute("id") || node.getAttribute("name"));
      if (emptyTarget) {
        var target = { node: node, offset: length, kind: "target" };
        targets.push(target);
        if (preserveReferences) bindings.push(target);
      }
      var href = preserveReferences && node.matches("a[href]") && normalizeText(node.textContent) &&
        materializedHttpUrl(node.getAttribute("href"));
      var reference = href ? { node: node, href: href, start: length, end: length } : null;
      if (reference) {
        references.push(reference);
        bindings.push({ kind: "open", offset: length, reference: reference });
      } else if (preserveReferences && !emptyTarget && !node.matches("pre") &&
          (node.hasAttribute("id") || node.matches("a[name]"))) {
        bindings.push({ kind: "target", node: node, offset: length });
      }
      var lines = codeSurfaceBlockLines(node);
      if (lines) {
        if (preserveBoundaryLines) append(codeSurfaceBoundaryText(lines, false));
        lines.forEach(function(line, index) { if (index) append("\n"); walk(line); });
        if (preserveBoundaryLines) append(codeSurfaceBoundaryText(lines, true));
      } else {
        Array.prototype.forEach.call(node.childNodes, walk);
      }
      if (reference) {
        reference.end = length;
        bindings.push({ kind: "close", offset: length, reference: reference });
      }
    }
    var nodes = Array.isArray(source) ? source : [source];
    nodes.forEach(function(node, index) { if (index) append("\n"); walk(node); });
    return { text: chunks.join(""), targets: targets, bindings: bindings, references: references };
  }

  function appendNamedCodeTargets(code, text, source, preserveBoundaryLines) {
    if (appendLinkedCodeReferences(code, text, source, preserveBoundaryLines)) return;
    var nodes = Array.isArray(source) ? source : [source];
    if (!source || !nodes.some(function(node) { return node.querySelector("a[id], a[name]"); })) {
      code.textContent = text;
      return;
    }
    var surface = namedCodeTargetSurface(source, false, preserveBoundaryLines);
    if (!surface.targets.length || cleanCodeText(surface.text, preserveBoundaryLines) !== text) {
      code.textContent = text;
      return;
    }
    var normalized = surface.text.replace(/\r\n?/g, "\n");
    var leading = preserveBoundaryLines ? 0 : (normalized.match(/^\n+/) || [""])[0].length;
    var cursor = 0, normalizedOffset = 0, previous = 0;
    surface.targets.forEach(function(target) {
      while (cursor < target.offset) {
        var width = surface.text[cursor] === "\r" && surface.text[cursor + 1] === "\n" ? 2 : 1;
        cursor += width;
        normalizedOffset++;
      }
      // Target offsets use the same boundary policy as the owning code. Complete
      // block programs retain their authored edge lines and every target there.
      var offset = Math.max(0, Math.min(text.length, normalizedOffset - leading));
      if (offset > previous) code.appendChild(document.createTextNode(text.slice(previous, offset)));
      var anchor = document.createElement("a");
      ["id", "name", "title", "class", "lang", "dir", "aria-label", "aria-labelledby"].forEach(function(attribute) {
        if (target.node.hasAttribute(attribute)) anchor.setAttribute(attribute, target.node.getAttribute(attribute));
      });
      var href = materializedHttpUrl(target.node.getAttribute("href"));
      if (href) anchor.setAttribute("href", href);
      code.appendChild(anchor);
      previous = offset;
    });
    if (previous < text.length) code.appendChild(document.createTextNode(text.slice(previous)));
  }

  function prunedNamedCodeTargetSource(sourceCode, cloneCode, sourceClones) {
    if (sourceClones.get(sourceCode) !== cloneCode) return null;
    var projectionValid = true;
    function project(node) {
      if (codeSurfaceExcluded(node)) return null;
      var emptyTarget = node.nodeType === 1 && node.matches("a[id], a[name]") &&
        !node.textContent && !node.children.length && (node.getAttribute("id") || node.getAttribute("name"));
      var copied = sourceClones.get(node);
      var retained = copied && cloneCode.contains(copied);
      // Empty bindings can be pruned before mapping. A mapped, removed wrapper
      // may still carry them, but must not restore hidden text or structural lines.
      // Some callers map before pruning, so mapping alone cannot admit a subtree.
      if (!emptyTarget && (!copied || !retained &&
          (node.nodeType !== 1 || elementOwnSubtreeHidden(node)))) return null;
      var projected = retained || emptyTarget ? node.cloneNode(false) : document.createDocumentFragment();
      // Use surviving block lines before restored zero-width bindings change the
      // child shape. Removed carriers contribute bindings, never their own lines.
      var lines = retained && node.nodeType === 1 && codeSurfaceBlockLines(copied);
      if (lines) {
        var projectedLines = [], pending = [], seenLine = false, mismatch = false;
        Array.prototype.forEach.call(node.childNodes, function(child) {
          var childCopy = sourceClones.get(child);
          var lineIndex = lines.indexOf(childCopy);
          var part = project(child);
          if (lineIndex >= 0) {
            if (lineIndex !== projectedLines.length || !part || part.nodeType !== 1) return;
            if (seenLine) projected.appendChild(document.createTextNode("\n"));
            pending.forEach(function(target) { projected.appendChild(target); });
            pending = [];
            projected.appendChild(part);
            projectedLines.push(lines[lineIndex]);
            seenLine = true;
          } else if (!childCopy || !cloneCode.contains(childCopy)) {
            if (part) pending.push(part);
          } else if (childCopy.parentNode !== copied) {
            mismatch = true;
          } else if (childCopy.nodeType === 3 &&
              (!projectedLines.length || projectedLines.length === lines.length)) {
            if (part) pending.push(part);
          }
        });
        if (mismatch || projectedLines.length !== lines.length) {
          projectionValid = false;
          return null;
        }
        pending.forEach(function(target) { projected.appendChild(target); });
        return projected;
      }
      Array.prototype.forEach.call(node.childNodes, function(child) {
        var projectedChild = project(child);
        if (projectedChild) projected.appendChild(projectedChild);
      });
      return projected;
    }
    var projected = project(sourceCode);
    return projectionValid ? projected : null;
  }

  function restorePrunedNamedCodeTargets(sourceRoot, sourceClones) {
    var programs = sourceRoot.tagName === "PRE" ? [sourceRoot] : sourceRoot.querySelectorAll("pre");
    programs.forEach(function(sourcePre) {
      var clonePre = sourceClones.get(sourcePre);
      if (!clonePre) return;
      var sourceCode = sourcePre.querySelector("code") || sourcePre;
      if (!sourceCode.querySelector("a[id], a[name]")) return;
      var cloneCode = clonePre.querySelector("code") || clonePre;
      // Source mappings retain visibility decisions, including removed empty line
      // targets. Project whole visible nodes before deriving structural line feeds.
      var projectedSource = prunedNamedCodeTargetSource(sourceCode, cloneCode, sourceClones);
      if (!projectedSource) return;
      var text = cleanCodeText(namedCodeTargetSurface(projectedSource, false, true).text, true);
      if (text !== cleanCodeText(namedCodeTargetSurface(cloneCode, false, true).text, true)) return;
      // Empty reference targets carry bindings, not hidden program text. Restore
      // them only when the visible clone already contains the entire program.
      cloneCode.replaceChildren();
      appendNamedCodeTargets(cloneCode, text, projectedSource, true);
    });
  }
