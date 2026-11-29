  function homepageLeadCollectionArticle(node, items) {
    if (node.tagName !== "ARTICLE" || !node.parentElement) return false;
    var owner = node.parentElement.closest("main, [role='main' i]");
    if (!owner || !owner.contains(node) || node.parentElement.closest("article")) return false;
    if (node.closest("header, nav, footer, aside, form, dialog, [role~='navigation' i], [role~='complementary' i]")) return false;

    var cards = new Set();
    items.forEach(function(item) {
      var card = item.card;
      var source = item.sourceNode;
      if (!card || card === node || !node.contains(card) || !source || source.tagName !== "A" ||
          !source.hasAttribute("href") || !card.contains(source) ||
          elementSubtreeHidden(card) || elementSubtreeHidden(source) ||
          listNodeWithinClosedDisclosure(card) || listNodeWithinClosedDisclosure(source)) return;
      for (var current = source; current; current = current.parentElement) {
        if (homepageLeadInterfaceOwner(current) || homepageLeadUnavailableOwner(current)) return;
        if (current === node) break;
      }
      if (materializedHttpUrl(source.getAttribute("href") || "")) cards.add(card);
    });
    var independent = Array.from(cards).filter(function(card) {
      var parent = card.parentElement;
      while (parent && parent !== node) {
        if (cards.has(parent)) return false;
        parent = parent.parentElement;
      }
      return true;
    });
    return independent.length >= 2;
  }

  function homepageLeadRepeatedTextRows(heading, itemCards) {
    if (!heading || !heading.parentElement) return [];
    var siblings = Array.from(heading.parentElement.children);
    if (siblings.filter(function(child) { return /^H[1-6]$/.test(child.tagName); }).length !== 1) return [];
    var group = siblings[siblings.indexOf(heading) + 1];
    if (!group || group.tagName !== "DIV" || elementSubtreeHidden(group) ||
        listNodeWithinClosedDisclosure(group)) return [];

    var forbidden = "a, button, input, select, textarea, form, nav, header, footer, aside, dialog, " +
      "details, summary, article, section, p, h1, h2, h3, h4, h5, h6, pre, code, blockquote, " +
      "img, picture, svg, video, audio, iframe, object, embed, canvas, table, ul, ol, dl, " +
      "[role], [tabindex], [contenteditable], [inert], [aria-disabled='true' i], " +
      "[autofocus], [popover], [popovertarget], [commandfor], [draggable='true' i]";
    if (group.matches(forbidden) || group.querySelector(forbidden)) return [];
    if ([group].concat(Array.from(group.querySelectorAll("*"))).some(function(node) {
      return homepageLeadRecordOwner(node, itemCards) || homepageLeadInterfaceOwner(node) ||
        homepageLeadUnavailableOwner(node) || Array.prototype.some.call(node.attributes, function(attribute) {
          return /^on/i.test(attribute.name);
        });
    })) return [];
    if (Array.from(group.children).some(function(row) {
      return row.tagName !== "DIV" || !row.children.length ||
        Array.from(row.children).some(function(field) {
          return field.tagName !== "DIV" || field.children.length > 0;
        }) || Array.from(row.childNodes).some(function(child) {
          return child.nodeType === Node.TEXT_NODE && normalizeText(child.nodeValue);
        });
    })) return [];
    if (Array.from(group.childNodes).some(function(child) {
      return child.nodeType === Node.TEXT_NODE && normalizeText(child.nodeValue);
    })) return [];

    var visibleRows = Array.from(group.children).filter(function(row) {
      return !elementSubtreeHidden(row) && !listNodeWithinClosedDisclosure(row);
    });
    var rows = visibleRows.map(function(row) {
      return Array.from(row.children).filter(function(field) {
        return !elementSubtreeHidden(field) && !listNodeWithinClosedDisclosure(field);
      }).map(function(field) {
        var clone = leadVisibleClone(field, true);
        return normalizeText(clone && clone.textContent || "");
      }).filter(Boolean);
    });
    if (rows.length < 2 || rows.some(function(row) { return row.length < 2; })) return [];
    return rows.map(function(row, index) {
      return { node: visibleRows[index], markdown: row.join(" — ") };
    });
  }

  function homepageLeadInformationalCards(heading, itemCards) {
    if (!heading || !heading.parentElement ||
        Array.from(heading.parentElement.children).filter(function(child) {
          return /^H[1-6]$/.test(child.tagName);
        }).length !== 1) return [];
    var group = heading.nextElementSibling;
    if (!group || group.tagName !== "DIV" || elementSubtreeHidden(group) ||
        listNodeWithinClosedDisclosure(group)) return [];
    var entries = Array.from(group.children);
    if (entries.length < 2) return [];
    var forbidden = "a, button, input, select, textarea, form, nav, header, footer, aside, dialog, " +
      "details, summary, article, section, iframe, object, embed, [role], [tabindex], [contenteditable], " +
      "[inert], [aria-controls], [aria-haspopup], [aria-expanded], [aria-disabled='true' i]";
    if (group.matches(forbidden) || group.querySelector(forbidden)) return [];
    if ([group].concat(Array.from(group.querySelectorAll("*"))).some(function(node) {
      return itemCards.has(node) || homepageLeadInterfaceOwner(node) || homepageLeadUnavailableOwner(node) ||
        Array.prototype.some.call(node.attributes || [], function(attribute) { return /^on/i.test(attribute.name); });
    })) return [];
    var parts = [];
    var valid = entries.every(function(entry) {
      if (elementSubtreeHidden(entry) || listNodeWithinClosedDisclosure(entry)) return false;
      var recordOwners = [entry].concat(Array.from(entry.querySelectorAll("*"))).filter(function(node) {
        return homepageLeadRecordOwner(node, itemCards);
      });
      if (recordOwners.length !== 1) return false;
      var headings = Array.from(entry.querySelectorAll("h1, h2, h3, h4, h5, h6"));
      var paragraphs = Array.from(entry.querySelectorAll("p"));
      if (headings.length !== 1 || paragraphs.length !== 1 ||
          !recordOwners[0].contains(headings[0]) || !recordOwners[0].contains(paragraphs[0]) ||
          elementSubtreeHidden(headings[0]) || elementSubtreeHidden(paragraphs[0])) return false;
      var visibleTitle = leadVisibleClone(headings[0], true);
      var visibleParagraph = leadVisibleClone(paragraphs[0], true);
      var title = normalizeText(visibleTitle && visibleTitle.textContent || "");
      var text = normalizeText(visibleParagraph && visibleParagraph.textContent || "");
      if (!title || !text || listNoiseText(text) || cookieNoticeText(text) || legalFooterText(text)) return false;
      parts.push({ node: headings[0], markdown: markdownFor(visibleTitle.outerHTML).trim() });
      parts.push({ node: paragraphs[0], markdown: markdownFor(visibleParagraph.outerHTML).trim() });
      return true;
    });
    return valid ? parts : [];
  }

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

  function homepageLeadLinkedArticle(link) {
    var card = link && link.closest("article");
    var interfaceSelector = "nav, header, footer, aside, form, button, dialog, " +
      "[role~='navigation'], [role~='complementary'], [role~='toolbar'], [role~='menu'], " +
      "[role~='menubar'], [role~='menuitem'], [role~='button'], [role~='dialog']";
    if (!card || !card.parentElement || card.closest(interfaceSelector) || link.closest(interfaceSelector) ||
        elementSubtreeHidden(card) || elementSubtreeHidden(link) ||
        listNodeWithinClosedDisclosure(card) || listNodeWithinClosedDisclosure(link)) return null;
    var visible = function(node) {
      return !elementSubtreeHidden(node) && !listNodeWithinClosedDisclosure(node);
    };
    if (Array.from(card.querySelectorAll("article")).some(visible)) return null;

    var parentArticle = card.parentElement.closest("article");
    if (parentArticle && !Array.from(parentArticle.querySelectorAll("article")).some(function(peer) {
      if (peer === card || peer.parentElement.closest("article") !== parentArticle ||
          !visible(peer) || peer.closest(interfaceSelector)) return false;
      var peerTitle = Array.from(peer.querySelectorAll("h1, h2, h3, h4, h5, h6")).some(function(heading) {
        return visible(heading) && !heading.closest(interfaceSelector);
      });
      var peerLink = Array.from(peer.querySelectorAll("a[href]")).some(function(candidate) {
        return visible(candidate) && !candidate.closest(interfaceSelector) &&
          !!materializedHttpUrl(candidate.getAttribute("href") || "");
      });
      return peerTitle && peerLink;
    })) return null;

    var headings = Array.from(card.querySelectorAll("h1, h2, h3, h4, h5, h6")).filter(visible);
    if (headings.length !== 1 || headings[0].closest(interfaceSelector + ", pre, code, kbd, samp, blockquote")) return null;
    var headingLinks = Array.from(headings[0].querySelectorAll("a[href]")).filter(visible);
    var enclosingLink = headings[0].closest("a[href]");
    if (enclosingLink && visible(enclosingLink)) headingLinks.push(enclosingLink);
    if (headingLinks.length !== 1 || !card.contains(headingLinks[0])) return null;
    var title = normalizeText(visibilityPrunedClone(headings[0], document).textContent || "");
    var links = Array.from(card.querySelectorAll("a[href]")).filter(visible);
    var url = materializedHttpUrl(link.getAttribute("href") || "");
    if (!title || !url || links.length < 2 || links.indexOf(link) === -1 ||
        links.indexOf(headingLinks[0]) === -1 || links.some(function(candidate) {
          return candidate.closest(interfaceSelector + ", pre, code, kbd, samp, blockquote") ||
            materializedHttpUrl(candidate.getAttribute("href") || "") !== url;
        })) return null;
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

  function homepageLeadAncestorDescription(lead, content, metadata) {
    var extraction = content && content.listExtraction;
    var description = extraction && extraction.ancestorDescription;
    var source = extraction && extraction.ancestorDescriptionSourceNode;
    if (!lead || !lead.root || !description || !source) return "";
    if (source !== lead.root) {
      if (source !== document.body || !source.contains(lead.root) || /[\[\]]|https?:\/\//i.test(description)) return "";
      var text = normalizeText(description);
      var matches = Array.from(lead.root.querySelectorAll("p")).filter(function(paragraph) {
        if (elementSubtreeHidden(paragraph) || normalizeText(paragraph.textContent) !== text) return false;
        if (paragraph.closest("article, li, tr, figure, dl, nav, aside, header, footer, form, [role='article'], [role='listitem'], [role='navigation'], [role='complementary']")) return false;
        return paragraph.parentElement === lead.root ||
          (paragraph.parentElement.tagName === "SECTION" && paragraph.parentElement.parentElement === lead.root);
      });
      if (matches.length !== 1) return "";
    }
    if (normalizeText(description) === normalizeText((metadata && metadata.excerpt) || "")) return "";
    return description;
  }
