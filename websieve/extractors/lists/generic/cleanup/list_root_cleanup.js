  function listOwnedCardMetadata(node) {
    if (!node || !node.classList || !Array.prototype.some.call(node.classList, function(name) {
      return /^(?:meta|metadata)$/i.test(name);
    })) return false;
    if (node.matches("nav, header, footer, aside, form, [role='navigation'], [role='menu'], [role='toolbar']") ||
        listNavigationNode(node)) return false;

    var card = closestGenericListCard(node.parentElement);
    var primary = card && genericListStructuredCardLink(card);
    if (!primary || node.contains(primary) || listCardNodeHidden(node) ||
        genericListInteractionOwner(node) || listExplicitAdvertisementOwner(node)) return false;

    var clone = visibilityPrunedClone(node, document);
    clone.querySelectorAll("nav, header, footer, aside, form, [role='navigation'], [role='menu'], [role='toolbar']").forEach(function(control) {
      control.remove();
    });
    stripUIWidgets(clone, { preserveCommentCounts: true });
    pruneClosedMarkdownDisclosures(clone);
    if (clone.querySelector("article, section, li, h1, h2, h3, h4, h5, h6, p, blockquote, ul, ol, table, pre, code, img, picture, video, audio, iframe, input, button")) return false;

    var links = Array.from(clone.querySelectorAll("a[href]"));
    if (!links.length || !links.every(function(link) {
      var url = materializedHttpUrl(link.getAttribute("href"));
      if (!url || genericListInteractionOwner(link)) return false;
      var declaredAuthor = link.closest("[rel~='author'], [itemprop~='author'], [data-author], [class*='author' i], [class*='byline' i]");
      if (declaredAuthor && clone.contains(declaredAuthor)) return true;
      var destination = new URL(url);
      return destination.origin === location.origin && /(?:^|\/)authors?(?:\/|$)/i.test(destination.pathname);
    })) return false;
    var times = Array.from(clone.querySelectorAll("time[datetime]"));
    if (!times.length || times.some(function(time) {
      return !normalizeText(time.getAttribute("datetime") || time.textContent || "");
    })) return false;

    links.concat(times).forEach(function(field) { field.remove(); });
    return /^[\s|·,;:–—\/()-]*$/.test(clone.textContent || "");
  }

  function captionedContentListGroups(root) {
    var groups = [];
    root.querySelectorAll("section").forEach(function(section) {
      if (!section.closest("main, [role='main']") || listDescriptionListInterface(section)) return;
      var heading = Array.from(section.children).find(function(child) { return child.matches("h2, h3, h4"); });
      var introduction = Array.from(section.children).find(function(child) {
        return child.matches("p") && normalizeText(child.textContent) && !child.querySelector("a, button, input");
      });
      if (!heading || !introduction) return;
      Array.from(section.children).forEach(function(container) {
        var peers = Array.from(container.children);
        if (peers.length < 2 || !peers.every(function(group) {
          var children = Array.from(group.children);
          var caption = children[0];
          var list = children[1];
          return children.length === 2 && caption && caption.matches("p[role='heading']") &&
            normalizeText(caption.textContent) && list && list.matches("ul, ol") &&
            !listDescriptionListInterface(group) && completeListDescriptionList(list);
        })) return;
        groups = groups.concat(peers);
      });
    });
    return groups;
  }

  function cleanupListRoot(root, producerProvenCardNodes, preservedOwnerNodes) {
    var structuredTables = structuredListTables(root);
    var contentListGroups = captionedContentListGroups(root);
    materializeArticleOwnedFooters(root);
    cleanupCookieChrome(root);
    stripTrackingPixels(root);
    resolveLazyImages(root);
    stripUIWidgets(root, { preserveCommentCounts: true });
    stripNavigationLeaks(root, function(node) {
      return contentListGroups.some(function(group) { return group === node || group.contains(node); });
    });
    root.querySelectorAll("header, footer, nav, menu, [role='navigation'], [role='menubar'], [role='menu'], [role='toolbar'], [role='banner'], [role='contentinfo'], [role='listbox']").forEach(function(el) {
      el.remove();
    });
    root.querySelectorAll("section, div, aside, form, ul, ol").forEach(function(el) {
      if (!listChromeNode(el)) return;
      if (structuredTables.some(function(table) {
        var header = el.parentElement;
        return header && header.matches("th") && table.contains(header) &&
          normalizeText(el.textContent || "");
      })) return;
      if (socialTopicOwnsArticleRecord(el)) return;
      if (socialRecordMetadataField(el)) return;
      var metadataOwner = el.parentElement;
      while (metadataOwner && metadataOwner !== root) {
        if (metadataOwner.__fetchUtilOwnedCardMetadata) return;
        metadataOwner = metadataOwner.parentElement;
      }
      if (authoredCardActionReference(el)) return;
      if (listOwnedCardMetadata(el)) {
        el.__fetchUtilOwnedCardMetadata = true;
        return;
      }
      if ((preservedOwnerNodes || []).indexOf(el) !== -1) return;
      if ((producerProvenCardNodes || []).some(function(card) {
        return card && (card === el || card.contains(el));
      })) return;
      if (listOwnedHeadingContainer(el)) {
        el.replaceWith.apply(el, Array.from(el.childNodes));
        return;
      }
      var recordRoots = genericListChromeOwnedRecordRoots(el);
      var missingProducerCard = (producerProvenCardNodes || []).some(function(card) {
        return card && el.contains(card) && !recordRoots.some(function(recordRoot) {
          return recordRoot !== el && recordRoot.contains(card);
        });
      });
      if (missingProducerCard) {
        el.replaceWith.apply(el, Array.from(el.childNodes));
        return;
      }
      if (recordRoots.length && el.parentNode) {
        recordRoots.forEach(function(recordRoot) {
          if (!homepageRootPath()) recordRoot.querySelectorAll("ul, ol, [role='list'], [class*='listing' i], [class*='grid' i], [class*='feed' i], [class*='results' i]").forEach(function(collection) {
            if (!listNoiseNode(collection)) return;
            var nestedRecords = Array.prototype.some.call(collection.querySelectorAll(genericListCardSelector()), function(card) {
              return !!genericListStructuredCardLink(card);
            });
            if (nestedRecords) collection.remove();
          });
          recordRoot.__fetchUtilChromeOwnedListRecords = true;
          el.parentNode.insertBefore(recordRoot, el);
        });
      }
      el.remove();
    });
    root.querySelectorAll('a[href^="#"]').forEach(function(el) {
      var text = normalizeText(el.textContent);
      if (!text || /^skip\s+(to\s+)?/i.test(text)) el.remove();
    });
    root.querySelectorAll("a, button").forEach(function(el) {
      var text = normalizeText(el.textContent).toLowerCase();
      if (/^(sign in|log in|login|register|subscribe|newsletter|follow us|follow|join now|create account|my account|account|menu|search)$/i.test(text)) {
        el.remove();
      }
    });
    return root;
  }

  function listHtmlWithoutUnsafeDestinations(root, contactGroups) {
    var clone = safeDeepClone(root, document);
    clone.removeAttribute("data-fetch-util-structured-card-field");
    clone.querySelectorAll("[data-fetch-util-structured-card-field]").forEach(function(node) {
      node.removeAttribute("data-fetch-util-structured-card-field");
    });
    clone.removeAttribute("data-fetch-util-owned-header-prose");
    clone.querySelectorAll("[data-fetch-util-owned-header-prose]").forEach(function(node) {
      node.removeAttribute("data-fetch-util-owned-header-prose");
    });
    var sourceLinks = contactGroups ? Array.from(root.querySelectorAll("a[href]")) : [];
    var links = Array.from(clone.querySelectorAll("a[href]"));
    if (root.matches("a[href]") && contactGroups) sourceLinks.unshift(root);
    if (clone.matches("a[href]")) links.unshift(clone);
    links.forEach(function(link, index) {
      var source = sourceLinks[index];
      var contact = sourceLinks.length === links.length && source && contactGroups &&
        source.getAttribute("href") === link.getAttribute("href") && source.textContent === link.textContent &&
        contactGroups.some(function(group) { return group.contains(source); });
      var href = contact ? materializedLinkUrl(link.getAttribute("href"), materializedTextAnchor(link)) :
        materializedHttpUrl(link.getAttribute("href"));
      if (!href) link.removeAttribute("href");
      else if (link === clone) link.setAttribute("href", href);
    });
    return clone.tagName === "A" ? clone.outerHTML : clone.innerHTML;
  }
