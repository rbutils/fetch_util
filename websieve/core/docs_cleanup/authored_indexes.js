function docsAuthoredCrossPageIndexes(root) {
  return withSourceVisibilityRead(function() {
    return Array.from(root.querySelectorAll("section")).filter(function(section) {
      if (sourceOwnershipInChrome(section) || elementSubtreeHidden(section)) return false;
      var heading = section.firstElementChild;
      if (!heading || !heading.matches("h2, h3, h4") || elementSubtreeHidden(heading) ||
          !/^(?:table of contents|contents)\s*¶?$/i.test(normalizeText(heading.textContent))) return false;
      var links = Array.from(section.querySelectorAll("ul a[href], ol a[href]")).filter(function(link) {
        return link.closest("section") === section && !elementSubtreeHidden(link) && !sourceOwnershipInChrome(link) &&
          !link.closest("button, [role='button'], [aria-controls]");
      });
      return links.some(function(link) {
        var href = link.getAttribute("href");
        if (!href || samePageFragmentLink(href)) return false;
        try {
          var url = new URL(href, location.href);
          return /^https?:$/.test(url.protocol) && !url.username && !url.password &&
            (url.origin + url.pathname + url.search) !== (location.origin + location.pathname + location.search);
        } catch (_error) {
          return false;
        }
      });
    });
  });
}
