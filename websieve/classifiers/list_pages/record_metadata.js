  function socialRecordMetadataKind(node) {
    if (!node || !node.classList) return "";
    var names = Array.from(node.classList);
    if (names.some(function(name) {
      return /^social[-_]author(?:(?:__|[-_])(?:name|link|text|label))?$/i.test(name);
    })) return "author";
    if (names.some(function(name) {
      return /^social[-_]date(?:(?:__|[-_])(?:text|label))?$/i.test(name);
    })) return "date";
    return "";
  }

  function socialRecordMetadataField(node) {
    var kind = socialRecordMetadataKind(node);
    if (!kind || listCardNodeHidden(node)) return false;
    var requested = node;
    var article = node.closest("article");
    if (!article || listCardNodeHidden(article)) return false;
    for (var parent = node.parentElement; parent && parent !== article; parent = parent.parentElement) {
      if (socialRecordMetadataKind(parent) === kind) node = parent;
    }
    var excluded = "nav, header, footer, aside, menu, form, button, details:not([open]), " +
      "[role='navigation'], [role='menu'], [role='menubar'], [role='toolbar'], [role='button'], " +
      "[data-testid*='share' i], [data-testid*='like' i]";
    if (requested.closest(excluded) || genericListInteractionOwner(requested) ||
        listExplicitAdvertisementOwner(requested)) return false;

    var current = requested;
    while (current && current !== article) {
      if (Array.from(current.classList || []).some(function(name) {
        return /(?:^|[-_])(?:share|rating|vote|like|dislike|follow|actions?|ad)(?:$|[-_])/i.test(name);
      })) return false;
      current = current.parentElement;
    }

    var headings = Array.from(article.querySelectorAll("h1, h2, h3, h4, h5, h6")).filter(function(heading) {
      return heading.closest("article") === article && !listCardNodeHidden(heading) &&
        !heading.closest(excluded) && normalizeText(heading.textContent || "");
    });
    if (headings.length !== 1) return false;
    var heading = headings[0];
    var primary = heading.closest("a[href]") || heading.querySelector("a[href]");
    var title = normalizeText(heading.textContent || "");
    if (!primary || listCardNodeHidden(primary) || !materializedHttpUrl(primary.getAttribute("href")) ||
        title.length < minimumListTitleLength(title) || genericListControlText(title)) return false;

    var clone = visibilityPrunedClone(node, document);
    if (clone.querySelector("article, section, nav, aside, form, button, input, select, textarea, " +
        "h1, h2, h3, h4, h5, h6, p, ul, ol, table, [role='button'], [role='toolbar']")) return false;
    var links = clone.matches("a[href]") ? [clone] : Array.from(clone.querySelectorAll("a[href]"));
    if (kind === "date") {
      if (links.length || !visiblePublicationDateLike(clone.textContent)) return false;
      var date = normalizeText(clone.textContent || "");
      // The shared parser accepts a comma in month-first dates but expects
      // day-first dates without one. Normalize that punctuation only; the
      // parser still validates the entire date and rejects trailing text.
      var parsedDate = date.replace(/^(\d{1,2}\s+[A-Za-z]+),\s*(?=\d{4}\b)/, "$1 ");
      return sourceOwnedPublishedDisplayDate(parsedDate).kind === "calendar";
    }
    if (!links.length || !links.every(function(link) {
      var url = materializedHttpUrl(link.getAttribute("href"));
      var text = normalizeText(link.textContent || "");
      var controls = Array.from(link.classList).some(function(name) {
        return /(?:^|[-_])(?:share|rating|vote|like|dislike|follow|actions?|ad)(?:$|[-_])/i.test(name);
      });
      return genericListAuthorMetadataNode(link) && !controls && !listExplicitAdvertisementOwner(link) &&
        url && url !== materializedHttpUrl(primary.getAttribute("href")) && text &&
        !genericListControlText(text) && !link.matches("[aria-controls], [aria-expanded], [aria-haspopup]");
    })) return false;
    if (clone.matches("a[href]")) return true;
    links.forEach(function(link) { link.remove(); });
    return /^(?:\s*by\b)?[\s|·,;:–—\/()-]*$/i.test(clone.textContent || "");
  }

  function socialRecordHeadlineMetadata(item, selectedSources) {
    var source = item && item.sourceNode;
    if (!source || item.card !== source || !source.matches("a[href]")) return null;
    var article = source.closest("article");
    var heading = source.closest("h1, h2, h3, h4, h5, h6");
    if (!article || !heading || heading.closest("article") !== article) return null;

    var primary = materializedHttpUrl(source.getAttribute("href"));
    var itemUrl = materializedHttpUrl(item.url || "");
    if (!primary || !itemUrl || listCanonicalKey(primary) !== listCanonicalKey(itemUrl)) return null;

    var fields = Array.from(article.querySelectorAll("[class*='social' i]")).filter(function(node) {
      return node.closest("article") === article && socialRecordMetadataField(node) && !source.contains(node);
    }).filter(function(node, _index, nodes) {
      return !nodes.some(function(parent) { return parent !== node && parent.contains(node); });
    });
    if (!fields.length || fields.some(function(node) {
      return !!(source.compareDocumentPosition(node) & Node.DOCUMENT_POSITION_PRECEDING) ||
        selectedSources && (selectedSources.has(node) ||
          Array.from(node.querySelectorAll("*")).some(function(child) { return selectedSources.has(child); }));
    })) return null;

    var rendered = fields.map(function(node) {
      return { kind: socialRecordMetadataKind(node), value: listTextWithReferences(node) };
    }).filter(function(field) { return field.value; });
    if (!rendered.length) return null;
    return {
      values: rendered.map(function(field) { return field.value; }),
      hasAuthor: rendered.some(function(field) { return field.kind === "author"; }),
      hasDate: rendered.some(function(field) { return field.kind === "date"; })
    };
  }
