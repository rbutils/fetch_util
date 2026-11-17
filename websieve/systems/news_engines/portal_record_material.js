  function homepageLeadPhysicalArticle(link) {
    var card = link && link.closest("article");
    var interfaceSelector = "nav, header, footer, aside, form, button, dialog, " +
      "[role~='navigation'], [role~='complementary'], [role~='toolbar'], [role~='menu'], " +
      "[role~='menubar'], [role~='menuitem'], [role~='button'], [role~='dialog']";
    if (!card || !card.parentElement || card.parentElement.closest("article") ||
        card.closest(interfaceSelector) || link.closest(interfaceSelector) ||
        elementSubtreeHidden(card) || elementSubtreeHidden(link) ||
        listNodeWithinClosedDisclosure(card) || listNodeWithinClosedDisclosure(link)) return null;
    var visible = function(node) {
      return !elementSubtreeHidden(node) && !listNodeWithinClosedDisclosure(node);
    };
    if (Array.from(card.querySelectorAll("article")).some(visible)) return null;
    var headings = Array.from(card.querySelectorAll("h1, h2, h3, h4, h5, h6")).filter(visible);
    if (headings.length !== 1 || headings[0].closest(interfaceSelector + ", pre, code, kbd, samp, blockquote") ||
        headings[0].closest("a[href]") || headings[0].querySelector("a[href]")) return null;
    var title = normalizeText(visibilityPrunedClone(headings[0], document).textContent || "");
    var links = Array.from(card.querySelectorAll("a[href]")).filter(visible);
    var url = materializedHttpUrl(link.getAttribute("href") || "");
    if (!title || !url || links.length !== 1 || links[0] !== link) return null;
    return { card: card, title: title };
  }

  function homepageLeadOwnsUnlinkedArticleHeading(item) {
    var card = item.card;
    var link = item.sourceNode;
    if (!card || card.localName !== "article" || !link || !card.contains(link)) return false;
    var headings = cardOwnedNodes(card, "h1, h2, h3, h4, h5, h6").filter(function(heading) {
      return !elementSubtreeHidden(heading) &&
        !heading.closest("pre, code, kbd, samp, blockquote, nav, aside, button, details, [role='navigation'], [role='toolbar'], [role='button'], [role='menuitem']");
    });
    if (headings.length !== 1 || headings[0].closest("a[href]") ||
        headings[0].querySelector("a[href]") || !normalizeText(headings[0].textContent)) return false;
    var destination = materializedHttpUrl(item.url || "");
    if (!destination) return false;
    var links = cardOwnedNodes(card, "a[href]").filter(function(other) { return !elementSubtreeHidden(other); });
    return links.indexOf(link) !== -1 && links.every(function(other) {
      var url = materializedHttpUrl(other.getAttribute("href"));
      return url && listCanonicalKey(url) === listCanonicalKey(destination);
    });
  }

  function homepageLeadMatchesSelectedRecords(lead, selected) {
    var extraction = selected && selected.listExtraction;
    var items = extraction && extraction.items;
    var clones = extraction && extraction.sourceClones;
    return clones && items && items.length === lead.items.length && lead.items.every(function(item, index) {
      return homepageLeadOwnsUnlinkedArticleHeading(item) &&
        clones.get(item.sourceNode) === items[index].sourceNode &&
        clones.get(item.card) === items[index].card;
    });
  }

  function homepageLeadRetainingSelectedMaterial(lead, selected, markdown) {
    if (!homepageLeadMatchesSelectedRecords(lead, selected)) return null;
    selected.markdown = markdown;
    selected.textContent = normalizeText(markdown);
    selected.listArbitrationMarkdown = markdown;
    if (selected.sectionMarkdownWithDescription) selected.sectionMarkdownWithDescription = markdown;
    return selected;
  }

  function homepageLeadForSelectedMaterial(lead, selected) {
    if (!homepageLeadMatchesSelectedRecords(lead, selected)) return lead;
    return Object.assign({}, lead, {
      items: lead.items.map(function(item) {
        return Object.assign({}, item, { sourceOrderedRepeatedRecord: true });
      })
    });
  }
