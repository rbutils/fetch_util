  function listDescriptionDisclosureLabel(el) {
    var details = el.parentElement;
    if (!details || details.tagName !== "DETAILS" ||
        Array.from(details.children).find(function(child) { return child.tagName === "SUMMARY"; }) !== el ||
        el.closest("nav, aside, footer, form, [role='navigation'], [role='menu'], [role='toolbar']")) return null;
    var label = el.cloneNode(true);
    pruneListCardVisibility(el, label);
    var markdown = markdownFor(label.innerHTML).trim();
    return markdown ? { node: el, markdown: markdown } : null;
  }
