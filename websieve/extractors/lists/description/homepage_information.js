  function listHomepageInformationParts(root, items, includeWithoutItems) {
    if ((!items || !items.length) && !includeWithoutItems) return [];
    return Array.from(root.querySelectorAll("[data-fetchutil-homepage-information]")).map(function(aside) {
      var markdown = markdownFor(aside.innerHTML).trim();
      return { node: aside, markdown: markdown };
    }).filter(function(part) { return part.markdown; });
  }
