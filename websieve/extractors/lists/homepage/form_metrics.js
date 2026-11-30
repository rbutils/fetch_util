  function preserveHomepageFormMetrics(source, root, sourceToVisible) {
    if (!homepageRootPath() || !document.body) return;
    var headings = Array.from(document.body.querySelectorAll("h1")).filter(function(heading) {
      return !elementVisuallyHidden(heading);
    });
    if (headings.length !== 1) return;
    var sourceHeading = headings[0];
    var sourceForm = sourceHeading.closest("form");
    var main = sourceForm && sourceForm.closest("main, [role='main']");
    if (!main || !source.contains(sourceForm) ||
        sourceForm.closest("nav, header, footer, aside, dialog, [role='navigation']")) return;
    var form = sourceToVisible.get(sourceForm);
    var heading = sourceToVisible.get(sourceHeading);
    if (!form || !heading || !root.contains(form) || !normalizeText(heading.textContent) ||
        heading.querySelector("a, button, input, select, textarea")) return;
    if (normalizeText(heading.textContent) !== normalizeText(sourceHeading.textContent)) return;
    for (var owner = sourceForm; owner; owner = owner.parentElement) {
      if (elementVisuallyHidden(owner) ||
          owner.matches("[hidden], [inert], [aria-hidden='true' i], [tabindex], [contenteditable], " +
            "[aria-controls], [aria-expanded], [aria-haspopup], [role='button'], [role='dialog']") ||
          Array.from(owner.attributes).some(function(attribute) { return /^on/i.test(attribute.name); })) return;
      if (owner === main) break;
    }
    var groups = Array.from(sourceForm.querySelectorAll("div")).filter(function(group) {
      var entries = Array.from(group.children);
      return entries.length >= 2 && entries.every(function(entry) {
        var link = entry.children.length === 1 && entry.firstElementChild;
        if (!link || !link.matches("a[href]") || link.children.length !== 2 ||
            !materializedHttpUrl(link.getAttribute("href"))) return false;
        var fields = Array.from(link.children);
        return fields.every(function(field) {
          return field.matches("div, span") && !field.children.length && normalizeText(field.textContent);
        }) && /^\d[\d.,\s]*\+?$/.test(normalizeText(fields[0].textContent)) &&
          /\p{L}/u.test(normalizeText(fields[1].textContent));
      });
    });
    if (groups.length !== 1) return;
    var group = groups[0];
    var visibleGroup = sourceToVisible.get(group);
    if (!visibleGroup || !form.contains(visibleGroup)) return;
    var unsafe = [sourceHeading, group].concat(Array.from(sourceHeading.querySelectorAll("*")), Array.from(group.querySelectorAll("*")));
    if (unsafe.some(function(node) {
      var visible = sourceToVisible.get(node);
      return !visible || !form.contains(visible) || elementVisuallyHidden(node) ||
          node.matches("[hidden], [inert], [aria-hidden='true' i], [role], [tabindex], [contenteditable], " +
          "[aria-controls], [aria-expanded], [aria-haspopup], button, input, select, textarea") ||
          Array.from(node.attributes).some(function(attribute) { return /^on/i.test(attribute.name); });
    })) return;
    for (var branch = sourceHeading.parentElement; branch && branch !== sourceForm; branch = branch.parentElement) {
      if (branch.matches("nav, aside, dialog, [role='navigation'], [hidden], [inert], [aria-hidden='true' i]") ||
          Array.from(branch.attributes).some(function(attribute) { return /^on/i.test(attribute.name); })) return;
    }
    for (var container = group.parentElement; container && container !== sourceForm; container = container.parentElement) {
      if (container.matches("nav, aside, dialog, [role='navigation'], [hidden], [inert], [aria-hidden='true' i]") ||
          Array.from(container.attributes).some(function(attribute) { return /^on/i.test(attribute.name); })) return;
    }
    var content = root.ownerDocument.createElement("aside");
    content.setAttribute("data-fetchutil-homepage-information", "true");
    content.appendChild(heading.cloneNode(true));
    Array.from(group.children).forEach(function(entry) {
      var original = entry.firstElementChild;
      var paragraph = root.ownerDocument.createElement("p");
      var link = root.ownerDocument.createElement("a");
      link.setAttribute("href", original.getAttribute("href"));
      link.textContent = Array.from(original.children).map(function(field) {
        return normalizeText(field.textContent);
      }).join(" ");
      paragraph.appendChild(link);
      content.appendChild(paragraph);
    });
    form.replaceWith(content);
  }
