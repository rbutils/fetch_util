function declaredPortalTickerControlOwner(node) {
  for (var current = node; current && !current.matches("body, html"); current = current.parentElement) {
    var names = [current.id || "", current.getAttribute("data-testid") || ""].concat(Array.from(current.classList || []));
    if (names.some(function(name) {
      var normalized = name.replace(/([a-z])([A-Z])/g, "$1-$2");
      return /(?:^|[-_])(?:share|social|rating|vote|like|dislike|follow|actions?|ad)(?:$|[-_])/i.test(normalized);
    })) return true;
  }
  return false;
}

function declaredPortalTickerUnavailable(node, root) {
  return !node || !!node.closest(
    "[hidden], [inert], [aria-hidden='true' i], nav, header, footer, aside, form, menu, dialog, button, " +
    "[role~='navigation' i], [role~='banner' i], [role~='contentinfo' i], [role~='complementary' i], " +
    "[role~='menu' i], [role~='toolbar' i], [role~='dialog' i], [role~='button' i]"
  ) || listNodeWithinClosedDisclosure(node) || elementVisuallyHidden(node) || sourceOwnershipArticleChrome(node, root) ||
    !!listExplicitAdvertisementOwner(node) || !!genericListInteractionOwner(node) ||
    !!node.closest(PROMO_CONTAINER_SELECTOR) || declaredPortalTickerControlOwner(node);
}

function declaredPortalBreakingCarousel(carousel, root) {
  if (root.contains(carousel) || carousel.contains(root) || declaredPortalTickerUnavailable(carousel, root)) return false;
  if (carousel.closest(".carousel-item:not(.active)")) return false;
  var common = sourceOwnershipCommonAncestor(root, carousel);
  if (!common || common.matches("body, html")) return false;
  for (var current = carousel; current && current !== common; current = current.parentElement) {
    var names = [current.id || ""].concat(Array.from(current.classList || []));
    if (names.some(function(name) { return /(?:^|[-_])breaking[-_]news(?:$|[-_])/i.test(name); })) return true;
  }
  return false;
}

function declaredPortalTickerLink(link, root) {
  if (declaredPortalTickerUnavailable(link, root)) return false;
  var href = link.getAttribute("href") || "";
  var url = materializedHttpUrl(href);
  if (!url || new URL(url).origin !== location.origin) return false;
  var visible = visibilityPrunedClone(link, document);
  visible.querySelectorAll("[hidden], [inert], [aria-hidden='true' i]").forEach(function(node) { node.remove(); });
  var text = normalizeText(visible.textContent || "");
  return !!text && !UI_ACTION_TEXT_PATTERN.test(text.toLowerCase());
}

function declaredPortalRemovableShareMarker(probe, value) {
  var independentNoise = AD_NETWORK_CONTAINER_SELECTOR +
    ", [class*='announcement-bar'], [class*='global-alert'], [id*='announcement-bar']";
  return probe.matches(SOCIAL_SHARE_AD_SELECTOR) &&
    !PROMO_ATTR_PATTERN.test(value) && !probe.matches(independentNoise);
}

function declaredPortalTickerSlide(slide, root) {
  if (declaredPortalTickerUnavailable(slide, root)) return null;
  var links = Array.from(slide.querySelectorAll("a[href]")).filter(function(link) {
    return link.closest(".carousel-item") === slide && declaredPortalTickerLink(link, root);
  });
  if (!links.length) return null;

  var sourceClones = new Map();
  var clone = visibilityPrunedClone(slide, document, sourceClones);
  slide.querySelectorAll("*").forEach(function(node) {
    var copied = sourceClones.get(node);
    if (!copied) return;
    if (node.closest(".carousel-item") !== slide || declaredPortalTickerUnavailable(node, root) ||
        (node.matches("a[href]") && !declaredPortalTickerLink(node, root))) copied.remove();
  });
  clone.querySelectorAll(SOCIAL_SHARE_AD_SELECTOR).forEach(function(node) {
    // Shared cleanup uses substring matches. Remove only the non-control
    // marker that matched, preserving independent ad and promotion evidence.
    Array.from(node.classList).forEach(function(name) {
      var probe = node.ownerDocument.createElement("div");
      probe.className = name;
      if (declaredPortalRemovableShareMarker(probe, name)) node.classList.remove(name);
    });
    ["id", "data-testid"].forEach(function(attribute) {
      if (!node.hasAttribute(attribute)) return;
      var probe = node.ownerDocument.createElement("div");
      probe.setAttribute(attribute, node.getAttribute(attribute));
      if (declaredPortalRemovableShareMarker(probe, node.getAttribute(attribute))) node.removeAttribute(attribute);
    });
  });
  clone = cleanClone(clone);
  cleanupAgentRoot(clone);
  var destinations = new Set(links.map(function(link) { return materializedHttpUrl(link.getAttribute("href")); }));
  var retained = Array.from(clone.querySelectorAll("a[href]")).some(function(link) {
    return destinations.has(materializedHttpUrl(link.getAttribute("href"))) && normalizeText(link.textContent || "");
  });
  return retained ? clone : null;
}

function declaredPortalAdjacentTickers(root) {
  var before = document.createDocumentFragment();
  var after = document.createDocumentFragment();
  Array.from(document.querySelectorAll(".carousel")).forEach(function(carousel) {
    if (!declaredPortalBreakingCarousel(carousel, root)) return;
    var destination = carousel.compareDocumentPosition(root) & Node.DOCUMENT_POSITION_FOLLOWING ? before : after;
    Array.from(carousel.querySelectorAll(".carousel-item.active")).forEach(function(slide) {
      if (slide.closest(".carousel") !== carousel) return;
      var clone = declaredPortalTickerSlide(slide, root);
      if (clone) destination.appendChild(clone);
    });
  });
  return { before: before, after: after };
}

function appendDeclaredPortalTickers(root, tickers) {
  root.insertBefore(tickers.before, root.firstChild);
  root.appendChild(tickers.after);
}
