  function listDescriptionOwnerCard(item) {
    var card = item && item.card;
    var itemUrl = materializedHttpUrl(item && item.url);
    if (!card || !itemUrl) return null;
    var primary = genericListStructuredCardLink(card);
    if (!primary || listCanonicalKey(materializedHttpUrl(primary.getAttribute("href")) || "") !== listCanonicalKey(itemUrl)) {
      return null;
    }
    if (item.contentCard) return item.contentCard;
    var headingUrls = {};
    cardOwnedNodes(card, "h1 a[href], h2 a[href], h3 a[href], h4 a[href]").forEach(function(link) {
      if (elementSubtreeHidden(link)) return;
      var url = materializedHttpUrl(link.getAttribute("href"));
      if (url) headingUrls[listCanonicalKey(url)] = true;
    });
    if (Object.keys(headingUrls).length !== 1) return null;
    var proseCount = cardOwnedNodes(card, "p").filter(function(paragraph) {
      return !elementSubtreeHidden(paragraph) && normalizeText(paragraph.textContent || "").length >= 24;
    }).length;
    if (!card.matches("article, [class~='story' i], [itemtype*='Article']") && proseCount < 2) return null;
    return card;
  }

  function listDescriptionItemValues(item, primaryUrls, primaryRecordKeys, readTableHeaders) {
    if (!item) return [];
    var values = [item.text].concat(listItemContextValues(item, primaryUrls, primaryRecordKeys, readTableHeaders));
    var ownerCard = listDescriptionOwnerCard(item);
    if (ownerCard) {
      var rendered = values.join("\n");
      cardOwnedNodes(ownerCard, "p, blockquote").forEach(function(block) {
        if (elementSubtreeHidden(block)) return;
        var expected = listTextWithReferences(block, false, item.url);
        if (expected && rendered.indexOf(expected) >= 0) values.push(block.textContent || "");
      });
    }
    return values.map(normalizeText).filter(Boolean);
  }

  function listDescriptionDuplicateCard(node, items) {
    var card = closestGenericListCard(node);
    if (!card || items.some(function(item) { return item && item.card === card; })) return null;

    var retained = new Set(items.map(function(item) {
      if (item && item.url) return listCanonicalKey(item.url);
      return item && item.canonicalKey;
    }).filter(Boolean));
    var duplicate = cardOwnedNodes(card, "a[href]").some(function(link) {
      var url = materializedHttpUrl(link.getAttribute("href"));
      return url && retained.has(listCanonicalKey(url));
    });
    return duplicate ? card : null;
  }

  function listDescriptionRecordClass(node) {
    return Array.prototype.some.call(node.classList || [], function(className) {
      return /(?:^|[-_])(?:card|story|teaser|item|result|news|post|entry)(?:$|[-_])/i.test(className) ||
        /(?:Card|Story|Teaser|Item|Result|News)(?:$|[A-Z])/.test(className);
    });
  }

  function listDescriptionReferencesRepresented(node, values, primaryReferences, primaryUrls) {
    return Array.prototype.every.call(node.querySelectorAll("a[href]"), function(link) {
      if (listCardNodeHidden(link)) return true;
      var url = materializedHttpUrl(link.getAttribute("href"));
      if (!url) return true;
      if (primaryReferences && primaryReferences.has(url)) return true;
      if (primaryUrls && primaryUrls.has(listCanonicalKey(url))) return true;
      return values.some(function(value) { return value.indexOf(url) >= 0; });
    });
  }

  function listOuterArticleDescriptions(root, items) {
    var parts = [];
    var covered = new WeakSet();
    var selected = new WeakSet();
    var paths = new WeakSet();
    var owners = new Set();
    (items || []).forEach(function(item) {
      if (!item.card) return;
      selected.add(item.card);
      for (var parent = item.card.parentElement; parent && root.contains(parent); parent = parent.parentElement) {
        paths.add(parent);
        if (item.card.matches("article") && parent.matches("article")) owners.add(parent);
        if (parent === root) break;
      }
    });
    var candidates = Array.from(owners).filter(function(owner) {
      return !selected.has(owner) && !listCardNodeHidden(owner) &&
        !owner.closest("nav, [role='navigation'], [role='menu'], [role='toolbar'], [role='button']");
    });

    function render(nodes) {
      if (!nodes.length) return;
      var clone = document.createElement("div");
      nodes.forEach(function(node) {
        if (node.nodeType === 1 && listCardNodeHidden(node)) return;
        var copy = node.cloneNode(true);
        if (node.nodeType === 1) pruneListCardVisibility(node, copy);
        clone.appendChild(copy);
      });
      var markdown = markdownFor(listHtmlWithoutUnsafeDestinations(clone)).trim();
      if (!markdown) return;
      parts.push({ node: nodes[0], sourceNodes: nodes.slice(), markdown: markdown });
      nodes.forEach(function(node) {
        covered.add(node);
        if (node.nodeType === 1) node.querySelectorAll("*").forEach(function(child) { covered.add(child); });
      });
    }

    function visit(owner) {
      var pending = [];
      Array.from(owner.childNodes).forEach(function(node) {
        if (selected.has(node)) {
          render(pending);
          pending = [];
        } else if (paths.has(node)) {
          render(pending);
          pending = [];
          visit(node);
        } else {
          pending.push(node);
        }
      });
      render(pending);
    }

    candidates.filter(function(owner) {
      return !candidates.some(function(other) { return other !== owner && other.contains(owner); });
    }).forEach(visit);
    return { parts: parts, covered: covered };
  }
