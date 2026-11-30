function pruneClosedContentDisclosures(root) {
  root.querySelectorAll("details:not([open])").forEach(function(disclosure) {
    if (disclosure.closest("pre, code")) return;
    var summary = Array.prototype.find.call(disclosure.children, function(child) { return child.tagName === "SUMMARY"; });
    Array.prototype.slice.call(disclosure.childNodes).forEach(function(child) {
      if (child !== summary) child.remove();
    });
  });
}

function plainTextWithoutClosedDisclosures(html, text) {
  if (typeof html !== "string" || typeof text !== "string" || !/<details\b/i.test(html)) return text;
  var template = document.createElement("template");
  template.innerHTML = html;
  if (!template.content.querySelector("details:not([open])")) return text;
  var original = template.content.textContent || "";
  var rawText = text === original;
  if (!rawText && text !== normalizeText(original)) return text;
  pruneClosedContentDisclosures(template.content);
  var projected = template.content.textContent || "";
  return rawText ? projected : normalizeText(projected);
}

function preserveSourceDisclosureLabels(root, sourceClones) {
  if (!sourceClones || !sourceClones.forEach) return;
  var idCounts = new Map();
  var ownerDocument = null;
  var buttons = [];
  sourceClones.forEach(function(clone, source) {
    if (!source || source.localName !== "button" || source.getAttribute("aria-expanded") !== "false" ||
        !source.hasAttribute("aria-controls") || !clone || clone.localName !== "button" || !root.contains(clone)) return;
    buttons.push([source, clone]);
    if (!ownerDocument) ownerDocument = source.ownerDocument;
  });
  if (!ownerDocument) return;
  ownerDocument.querySelectorAll("[id]").forEach(function(node) {
    idCounts.set(node.id, (idCounts.get(node.id) || 0) + 1);
  });
  var labels = new WeakMap();
  function ownedLabel(button) {
    if (labels.has(button)) return labels.get(button);
    var result = proveOwnedLabel(button);
    labels.set(button, result);
    return result;
  }
  function proveOwnedLabel(button) {
    if (!button.isConnected || !button.closest("main, article, [role='main'], [itemprop~='articleBody' i]") ||
        button.closest("nav, aside, form, dialog, [inert], [aria-hidden='true' i], pre, code, [role~='menu' i], [role~='toolbar' i]") ||
        elementVisuallyHidden(button) || linkedButtonInsideClosedBody(button) ||
        button.getAttribute("aria-expanded") !== "false" ||
        button.matches("[aria-haspopup]:not([aria-haspopup='false']), [aria-pressed], [form], [formaction], " +
          "[role~='tab' i], [role~='menuitem' i], [role~='switch' i], [role~='checkbox' i], [role~='radio' i]") ||
        /^(submit|reset)$/i.test(button.getAttribute("type") || "")) return null;
    var id = button.getAttribute("aria-controls");
    if (!id || /\s/.test(id) || !button.id) return null;
    var item = button.parentElement;
    var panel = button.nextElementSibling;
    if (!item || item.firstElementChild !== button || !panel || panel.id !== id ||
        panel.getAttribute("aria-labelledby") !== button.id ||
        !elementVisuallyHidden(panel) || !item.parentElement || !item.parentElement.parentElement) return null;
    if (idCounts.get(id) !== 1 || idCounts.get(button.id) !== 1) return null;
    if (button.querySelector("a, button, input, select, textarea, img, picture, svg:not([role='presentation']), video, audio, [contenteditable], [tabindex]")) return null;
    var label = normalizeText(button.innerText || button.textContent || "");
    if (!label || cookieNoticeText(label) || utilityHeadingText(label) || playerControlText(label) ||
        BUTTON_ACTION_TEXT_PATTERN.test(label)) return null;
    return { label: label, group: item.parentElement.parentElement, item: item.parentElement };
  }
  var groups = new WeakMap();
  buttons.forEach(function(pair) {
    var source = pair[0], clone = pair[1];
    var proof = ownedLabel(source);
    if (!proof || normalizeText(clone.textContent || "") !== proof.label) return;
    var peers = groups.get(proof.group);
    if (!peers) {
      peers = Array.from(proof.group.children).filter(function(item) {
        var button = item.querySelector("button");
        var peer = button && ownedLabel(button);
        return peer && peer.group === proof.group && peer.item === item;
      });
      groups.set(proof.group, peers);
    }
    if (peers.length < 2 || peers.indexOf(proof.item) === -1) return;
    var replacement = clone.ownerDocument.createElement("p");
    replacement.textContent = proof.label;
    clone.replaceWith(replacement);
    sourceClones.set(source, replacement);
  });
}

function nestedDisclosureResourceLink(link) {
  if (!normalizeText(link.textContent || "") ||
      link.closest("[inert], [aria-hidden='true' i], nav, form, [role~='navigation' i], [role~='menu' i], " +
        "[role~='menubar' i], [role~='toolbar' i]") || elementVisuallyHidden(link)) return false;
  if (!materializedLinkUrl(link.getAttribute("href"), true)) return false;
  if (link.matches("[role], [tabindex], [contenteditable], [aria-controls], [aria-expanded], [aria-haspopup], [aria-pressed]") ||
      link.querySelector("button, input, select, textarea, [role], [tabindex], [contenteditable], [aria-controls], [aria-expanded], [aria-haspopup], [aria-pressed]")) return false;
  return true;
}

function nestedDisclosureContents(button, sourceQuestion) {
  if (!button || button.localName !== "button") return null;
  var headings = button.querySelectorAll("h1, h2, h3, h4, h5, h6");
  if (headings.length !== 1 || button.closest("[inert], [aria-hidden='true' i], pre, code, kbd, samp") ||
      linkedButtonInsideClosedBody(button) || elementVisuallyHidden(button)) return null;
  if (/^(submit|reset)$/i.test(button.getAttribute("type") || "") ||
      button.matches("[form], [formaction], [formenctype], [formmethod], [formnovalidate], [formtarget], [aria-pressed], " +
        "[role~='tab' i], [role~='menuitem' i], [role~='switch' i], [role~='checkbox' i], [role~='radio' i]")) return null;
  var heading = headings[0];
  if (heading.closest("[inert], [aria-hidden='true' i]") || elementVisuallyHidden(heading)) return null;
  if (button.querySelector("button, input, select, textarea, [contenteditable='true']")) return null;
  var text = normalizeText(heading.innerText || heading.textContent || "");
  if (!meaningfulDisclosureHeading(button, heading, text, sourceQuestion)) return null;

  var links = Array.from(button.querySelectorAll("a[href]")).filter(function(link) {
    return !heading.contains(link) && nestedDisclosureResourceLink(link);
  });
  var linkSet = new Set(links);
  var headingOwner = heading.closest("a[href]");
  if (headingOwner && button.contains(headingOwner) && !linkSet.has(headingOwner)) return null;

  var unownedMedia = Array.from(button.querySelectorAll("img, picture, video, audio, canvas, object, embed, iframe, math, table, pre")).some(function(node) {
    if (heading.contains(node) || linkSet.has(node.closest("a[href]"))) return false;
    if (node.closest("[inert], [aria-hidden='true' i]") || elementVisuallyHidden(node)) return false;
    if (node.localName === "img" && node.hasAttribute("alt") && node.getAttribute("alt") === "") return false;
    return true;
  });
  if (unownedMedia) return null;

  var walker = button.ownerDocument.createTreeWalker(button, NodeFilter.SHOW_TEXT);
  while (walker.nextNode()) {
    var node = walker.currentNode;
    if (!normalizeText(node.data)) continue;
    var parent = node.parentElement;
    var hidden = !parent || parent.closest("[inert], [aria-hidden='true' i]") || elementVisuallyHidden(parent);
    if (heading.contains(node)) {
      if (hidden) return null;
      continue;
    }
    if (hidden) continue;
    if (!linkSet.has(parent.closest("a[href]"))) return null;
  }

  var pieces = Array.from(button.querySelectorAll("h1, h2, h3, h4, h5, h6, a[href]")).filter(function(node) {
    return node === heading ? !headingOwner || !button.contains(headingOwner) : linkSet.has(node);
  });
  return { heading: heading, pieces: pieces };
}

function nestedDisclosureHeading(button) {
  var contents = nestedDisclosureContents(button);
  return contents && contents.heading;
}

function preserveNestedDisclosureHeading(button, sourceQuestion) {
  var contents = nestedDisclosureContents(button, sourceQuestion);
  if (!contents) return null;
  var fragment = button.ownerDocument.createDocumentFragment();
  contents.pieces.forEach(function(piece) {
    piece.querySelectorAll("*").forEach(function(node) {
      if (node.matches("[inert], [aria-hidden='true' i]") || elementVisuallyHidden(node)) node.remove();
    });
    fragment.appendChild(piece);
  });
  button.replaceWith(fragment);
  return contents.heading;
}
