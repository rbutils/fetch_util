  function genericListMediaRecord(node, destination) {
    var headings = Array.from(node.querySelectorAll("h1, h2, h3, h4, h5, h6")).filter(function(heading) {
      return !heading.closest("a[href]") && !listCardNodeHidden(heading) && normalizeText(heading.textContent);
    });
    var images = Array.from(node.querySelectorAll("img[src]")).filter(function(image) {
      return !listCardNodeHidden(image) && materializedHttpUrl(image.getAttribute("src"));
    });
    var links = Array.from(node.querySelectorAll("a[href]")).filter(function(link) { return !listCardNodeHidden(link); });
    if (!headings.length || !images.length || !links.length) return false;
    var primary = destination || materializedHttpUrl(links[0].getAttribute("href"));
    return !!primary && links.every(function(link) {
      var url = materializedHttpUrl(link.getAttribute("href"));
      return url && listCanonicalKey(url) === listCanonicalKey(primary);
    });
  }

  function genericListPairedMediaCard(link) {
    if (!link || !link.matches || !link.matches("a[href]") || listCardNodeHidden(link) ||
        link.closest("nav, header, footer, aside, menu, form, [role='navigation'], [role='menu'], [role='menubar'], [role='toolbar']")) return null;
    var url = materializedHttpUrl(link.getAttribute("href"));
    if (!url) return null;
    var parent = link.parentElement;
    while (parent && !parent.matches("main, body, html, article, li, tr, .post, .entry, .product, .product-tile, [itemtype$='/Product']")) {
      if (listCardNodeHidden(parent) || listChromeNode(parent)) return null;
      var links = Array.from(parent.querySelectorAll("a[href]")).filter(function(anchor) { return !listCardNodeHidden(anchor); });
      if (links.length > 2) return null;
      if (links.length === 2 && links.every(function(anchor) { return materializedHttpUrl(anchor.getAttribute("href")) === url; })) {
        var image = links.find(function(anchor) {
          return Array.from(anchor.querySelectorAll("img[src]")).some(function(node) {
            return !listCardNodeHidden(node) && materializedHttpUrl(node.getAttribute("src"));
          });
        });
        var name = links.find(function(anchor) {
          var text = normalizeText(anchor.textContent);
          return anchor !== image && !anchor.querySelector("img") && text.length >= minimumListTitleLength(text) &&
            !genericListControlText(text) && !looksLikeFooterLink(text, url);
        });
        var branches = Array.from(parent.children).filter(function(node) {
          return !node.matches("script, style, template") && !listCardNodeHidden(node);
        });
        if (image && name && branches.length === 2 && branches.every(function(branch) {
          return branch.contains(image) !== branch.contains(name);
        }) && !Array.from(parent.childNodes).some(function(node) { return node.nodeType === 3 && normalizeText(node.textContent); })) return parent;
      }
      parent = parent.parentElement;
    }
    return null;
  }

  function genericListHeadingImageCard(link) {
    if (!link || !link.matches("a[href]") || listCardNodeHidden(link)) return null;
    var heading = link.closest("h1, h2, h3, h4");
    var url = materializedHttpUrl(link.getAttribute("href"));
    if (!heading || !url || heading.querySelectorAll("a[href]").length !== 1) return null;
    var parent = heading.parentElement;
    while (parent && !parent.matches("main, body, html, article, li, tr, nav, header, footer, aside")) {
      if (listCardNodeHidden(parent) || listChromeNode(parent)) return null;
      var headings = Array.from(parent.querySelectorAll("h1, h2, h3, h4, h5, h6")).filter(function(node) {
        return !listCardNodeHidden(node) && normalizeText(node.textContent);
      });
      if (headings.length !== 1 || headings[0] !== heading) return null;
      var images = Array.from(parent.querySelectorAll("a[href]")).filter(function(anchor) {
        return anchor !== link && materializedHttpUrl(anchor.getAttribute("href")) === url &&
          anchor.querySelector("img[src]");
      });
      if (images.length === 1 && !heading.contains(images[0])) {
        var outer = parent.parentElement;
        while (outer && !outer.matches("main, body, html, nav, header, footer, aside")) {
          if (outer.matches(genericListCardSelector(false))) {
            var outerHeadings = Array.from(outer.querySelectorAll("h1, h2, h3, h4, h5, h6")).filter(function(node) {
              return !listCardNodeHidden(node) && normalizeText(node.textContent);
            });
            if (outerHeadings.length === 1 && outerHeadings[0] === heading) return outer;
            break;
          }
          if (outer.matches("article, li, tr")) break;
          if (outer.matches("section") &&
              (outer.firstElementChild !== parent || !parent.nextElementSibling)) break;
          var hasPeer = outer.parentElement && Array.from(outer.parentElement.children).some(function(sibling) {
            if (sibling === outer || listCardNodeHidden(sibling)) return false;
            return Array.from(sibling.querySelectorAll("h1 a[href], h2 a[href], h3 a[href], h4 a[href]")).some(function(title) {
              var peerUrl = materializedHttpUrl(title.getAttribute("href"));
              return peerUrl && Array.from(sibling.querySelectorAll("a[href]")).some(function(anchor) {
                return anchor !== title && anchor.querySelector("img[src]") &&
                  materializedHttpUrl(anchor.getAttribute("href")) === peerUrl;
              });
            });
          });
          if (hasPeer && outer.querySelectorAll("h1, h2, h3, h4, h5, h6").length === 1) return outer;
          outer = outer.parentElement;
        }
        return parent;
      }
      parent = parent.parentElement;
    }
    return null;
  }

  function genericListHeadingBeforeImageCards(link, fallback) {
    var heading = link && link.closest && link.closest("h1, h2, h3, h4");
    if (!heading || !fallback || !fallback.contains(heading) ||
        heading.closest("article, li, tr, nav, header, footer, aside")) return null;
    var records = [];
    var links = fallback.querySelectorAll("h1 a[href], h2 a[href], h3 a[href], h4 a[href]");
    for (var index = 0; index < links.length; index += 1) {
      var other = links[index];
      if (other === link || !(heading.compareDocumentPosition(other) & Node.DOCUMENT_POSITION_FOLLOWING)) continue;
      var owner = genericListHeadingImageCard(other);
      if (!owner || !fallback.contains(owner) || owner.contains(heading)) continue;
      if (records.some(function(record) { return record.contains(owner) || owner.contains(record); })) continue;
      records.push(owner);
      if (records.length === 2) return heading;
    }
    return null;
  }

  function genericListImageTitleCard(link) {
    if (!link || !link.matches || !link.matches("a[href]") || listCardNodeHidden(link) ||
        link.closest("nav, header, footer, aside, menu, form, [role='navigation'], [role='menu'], [role='menubar'], [role='toolbar']")) return null;
    var url = materializedHttpUrl(link.getAttribute("href"));
    var destinationPath = "";
    var text = normalizeText(link.textContent);
    if (!url || !text || genericListControlText(text) || looksLikeFooterLink(text, url)) return null;
    try {
      var destination = new URL(url);
      destinationPath = destination.origin + destination.pathname;
    } catch (_error) {
      return null;
    }
    if (text.length >= minimumListTitleLength(text)) return null;
    if (!link.matches("[class*='title' i], [class*='name' i]") &&
        !link.closest("h1, h2, h3, h4, [class*='title' i], [class*='name' i]")) return null;

    var card = link.parentElement;
    while (card && card !== document.body) {
      if (!listCardNodeHidden(card) && !listChromeNode(card)) {
        var titleLinks = Array.from(card.querySelectorAll("a[href]")).filter(function(anchor) {
          if (listCardNodeHidden(anchor) || anchor.querySelector("img")) return false;
          var anchorText = normalizeText(anchor.textContent);
          return !!anchorText && !genericListControlText(anchorText) && !looksLikeFooterLink(anchorText, url) &&
            (anchor.matches("[class*='title' i], [class*='name' i]") ||
              !!anchor.closest("h1, h2, h3, h4, [class*='title' i], [class*='name' i]"));
        });
        if (titleLinks.length !== 1 || titleLinks[0] !== link) {
          card = card.parentElement;
          continue;
        }
        var destinationLinks = Array.from(card.querySelectorAll("a[href]")).filter(function(anchor) {
          if (listCardNodeHidden(anchor)) return false;
          var anchorUrl = materializedHttpUrl(anchor.getAttribute("href"));
          if (!anchorUrl) return false;
          try {
            var anchorDestination = new URL(anchorUrl);
            return anchorDestination.origin + anchorDestination.pathname === destinationPath;
          } catch (_error) {
            return false;
          }
        });
        var hasImage = Array.from(card.querySelectorAll("img[src]")).some(function(image) {
          return !listCardNodeHidden(image) && materializedHttpUrl(image.getAttribute("src"));
        });
        var peers = card.parentElement && Array.from(card.parentElement.children).filter(function(peer) {
          if (peer.tagName !== card.tagName || listCardNodeHidden(peer)) return false;
          var sharedClass = Array.from(card.classList || []).some(function(className) {
            return className.length >= 4 && peer.classList.contains(className);
          });
          return sharedClass && !!peer.querySelector("img[src]") && !!peer.querySelector("a[href]");
        });
        if (destinationLinks.length >= 2 && hasImage && peers && peers.length >= 3) return card;
      }
      card = card.parentElement;
    }
    return null;
  }
