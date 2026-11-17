  function homepageLeadShortRecordText(card, link) {
    if (!card || !link || card.tagName !== "DIV" || link.parentElement !== card ||
        card.children.length !== 1 || link.children.length !== 0) return "";
    var afterLink = false;
    var detail = "";
    var valid = Array.from(card.childNodes).every(function(node) {
      if (node === link) {
        afterLink = true;
        return true;
      }
      if (node.nodeType === Node.COMMENT_NODE) return true;
      if (node.nodeType !== Node.TEXT_NODE) return false;
      if (!afterLink && normalizeText(node.nodeValue || "")) return false;
      if (afterLink) detail += node.nodeValue || "";
      return true;
    });
    return valid ? normalizeText(detail) : "";
  }

  function homepageLeadShortRecordAvailable(link, card, root) {
    var main = card.closest("main, [role='main' i]");
    if (!main || !root.contains(main) || elementSubtreeHidden(card) || elementSubtreeHidden(link) ||
        listNodeWithinClosedDisclosure(card) || listNodeWithinClosedDisclosure(link)) return false;
    for (var node = link; node; node = node.parentElement) {
      if (homepageLeadInterfaceOwner(node) || homepageLeadUnavailableOwner(node) ||
          node.matches("button, [role~='button' i], [role~='menuitem' i], [contenteditable]:not([contenteditable='false' i])")) {
        return false;
      }
      if (node === root) return true;
    }
    return false;
  }

  function homepageLeadWithSelectedShortRecords(lead, content) {
    var extraction = content && content.listExtraction;
    var clones = extraction && extraction.sourceClones;
    if (!lead || !lead.root || !lead.items || !extraction || !clones || !extraction.sourceNode ||
        (extraction.sourceNode !== lead.root && !lead.root.contains(extraction.sourceNode))) return lead;

    var selected = extraction.items.filter(function(item) {
      var title = normalizeText(item && item.text || "");
      return title && title.length < 12 && item.sourceNode && item.card;
    });
    if (!selected.length) return lead;
    var targets = new Set();
    selected.forEach(function(item) {
      targets.add(item.sourceNode);
      targets.add(item.card);
    });
    var sources = new Map();
    clones.forEach(function(clone, source) {
      if (!targets.has(clone)) return;
      sources.set(clone, sources.has(clone) ? null : source);
    });
    var existing = new Set(lead.items.map(function(item) {
      var url = materializedHttpUrl(item.url || "");
      return url && homepageCanonicalUrl(url);
    }).filter(Boolean));
    var candidates = [];
    selected.forEach(function(item) {
      var link = sources.get(item.sourceNode);
      var card = sources.get(item.card);
      if (!link || !card || link.tagName !== "A" || !extraction.sourceNode.contains(card) ||
          !homepageLeadShortRecordAvailable(link, card, lead.root)) return;
      var url = materializedHttpUrl(link.getAttribute("href") || "");
      var title = normalizeText(link.textContent || "");
      var detail = homepageLeadShortRecordText(card, link);
      var cloneDetail = homepageLeadShortRecordText(item.card, item.sourceNode);
      if (!url || url !== materializedHttpUrl(item.url || "") ||
          !title || title !== normalizeText(item.text || "") ||
          title !== normalizeText(item.sourceNode.textContent || "") ||
          rejectedHomepageLeadText(title, link.getAttribute("href") || "") || leadTitle(link) ||
          !detail || detail !== cloneDetail || detail !== normalizeText(item.detail || "") ||
          listNoiseNode(card) || listNoiseText(detail)) return;
      var key = homepageCanonicalUrl(url);
      if (existing.has(key) || lead.items.some(function(current) {
        var owner = current.card;
        var source = current.sourceNode;
        return (owner && (owner === card || owner.contains(card) || card.contains(owner))) ||
          (source && card.contains(source));
      })) return;
      candidates.push({ key: key, item: {
        text: title, url: url, detail: detail, card: card, sourceNode: link
      } });
    });
    var additions = candidates.filter(function(candidate) {
      return candidates.filter(function(other) { return other.key === candidate.key; }).length === 1;
    }).map(function(candidate) { return candidate.item; });
    if (!additions.length || lead.items.some(function(item) {
      var node = item.orderNode || item.sourceNode || item.card;
      return !node || !lead.root.contains(node);
    })) return lead;
    var items = lead.items.concat(additions);
    items.sort(function(left, right) {
      var leftNode = left.orderNode || left.sourceNode || left.card;
      var rightNode = right.orderNode || right.sourceNode || right.card;
      var position = leftNode.compareDocumentPosition(rightNode);
      return position & Node.DOCUMENT_POSITION_FOLLOWING ? -1 : position & Node.DOCUMENT_POSITION_PRECEDING ? 1 : 0;
    });
    return Object.assign({}, lead, { items: items });
  }
