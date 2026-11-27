  function listOwnedHeadingContainer(node) {
    if (!homepageRootPath() || !node.parentElement) return false;
    var sectionHeader = node.matches("header") && node.parentElement.matches("section");
    var collectionHeader = node.matches("header") && node.parentElement.matches("div");
    if (!sectionHeader && !collectionHeader && !node.matches("div, section")) return false;
    if ((sectionHeader || collectionHeader ? node.parentElement : node).closest("nav, header, footer, form, menu, [role='navigation'], [role='menu'], [role='toolbar'], [role='banner'], [role='contentinfo']")) return false;
    if (node.matches("[role='banner'], [role='navigation'], [role='menu'], [role='toolbar']")) return false;
    var hints = [node.id, node.className].join(" ").replace(/([a-z\d])([A-Z])/g, "$1 $2");
    if (!sectionHeader && !collectionHeader && !/(?:^|[\s_-])header(?:$|[\s_-])/i.test(hints)) return false;
    var headings = node.querySelectorAll("h1, h2, h3, h4, h5, h6");
    var content = node.cloneNode(true);
    if (sectionHeader) content.querySelectorAll("nav, menu, button, [role='navigation'], [role='menu'], [role='toolbar']").forEach(function(control) { control.remove(); });
    if (headings.length !== 1 || !normalizeText(headings[0].textContent) ||
        normalizeText(content.textContent) !== normalizeText(headings[0].textContent)) return false;
    if (collectionHeader) return listOwnedArticleCollectionHeader(node, headings[0]);

    var destinations = new Set();
    function admit(link, text, media) {
      if (!link || node.contains(link)) return;
      if (sectionHeader && link.closest("section") !== node.parentElement) return;
      var href = link.getAttribute("href");
      var url = materializedHttpUrl(href);
      if (!url || !text || url.split("#")[0] === location.href.split("#")[0]) return;
      if (!media && text.length < minimumListTitleLength(text)) return;
      if (genericListControlText(text) || looksLikeFooterLink(text, href)) return;
      destinations.add(url);
    }
    node.parentElement.querySelectorAll("h1 a[href], h2 a[href], h3 a[href], h4 a[href], a[href] h1, a[href] h2, a[href] h3, a[href] h4").forEach(function(heading) {
      admit(heading.closest("a[href]"), normalizeText(heading.textContent), false);
    });
    node.parentElement.querySelectorAll("a[href] img").forEach(function(image) {
      var link = image.closest("a[href]");
      var text = normalizeText(link.textContent) || normalizeText(link.getAttribute("aria-label")) || normalizeText(image.getAttribute("alt"));
      admit(link, text, true);
    });
    return destinations.size >= 2 || listOwnedMediaSectionHeading(node, headings[0]);
  }

  function listOwnedArticleCollectionHeader(header, heading) {
    var owner = header.parentElement;
    if (owner.matches("[role='main']") ||
        owner.closest("aside, article, li, [role='complementary'], [role='search']") ||
        listCardNodeHidden(header) || listCardNodeHidden(heading) ||
        listNavigationNode(owner) || genericListInteractionOwner(owner) || listExplicitAdvertisementOwner(owner) ||
        header.querySelector("a[href], nav, menu, form, input, button, select, textarea, img, picture, video, svg, [role='button'], [role='navigation'], [role='menu'], [role='toolbar']") ||
        genericListControlText(normalizeText(heading.textContent))) return false;

    var branch = header.nextElementSibling;
    if (!branch || !branch.matches("div, section, ul, ol") || branch.nextElementSibling ||
        listCardNodeHidden(branch) || listNavigationNode(branch) ||
        genericListInteractionOwner(branch) || listExplicitAdvertisementOwner(branch)) return false;
    var groups = [branch].concat(Array.from(branch.querySelectorAll("div, section, ul, ol")));
    var chrome = "nav, header, footer, aside, form, menu, [role='navigation'], [role='menu'], [role='toolbar'], [role='banner'], [role='contentinfo'], [role='complementary']";
    return groups.some(function(group) {
      if (group.closest(chrome) || group.closest("article, li") || listCardNodeHidden(group) ||
          listNavigationNode(group) || genericListInteractionOwner(group) || listExplicitAdvertisementOwner(group)) return false;
      var records = Array.from(group.children);
      if (records.length < 2 || !records.every(function(record) { return record.matches("article"); })) return false;
      var destinations = new Set();
      return records.every(function(record) {
        if (listCardNodeHidden(record) || genericListInteractionOwner(record) || listExplicitAdvertisementOwner(record)) return false;
        var links = Array.from(record.querySelectorAll("h1 a[href], h2 a[href], h3 a[href], h4 a[href], a[href] h1, a[href] h2, a[href] h3, a[href] h4"))
          .map(function(node) { return node.matches("a[href]") ? node : node.closest("a[href]"); })
          .filter(function(link, index, all) { return link && all.indexOf(link) === index; });
        if (links.length !== 1) return false;
        var link = links[0];
        var title = normalizeText(link.textContent);
        var url = materializedHttpUrl(link.getAttribute("href"));
        if (!url || url.split("#")[0] === location.href.split("#")[0] ||
            !title || title.length > 220 ||
            listCardNodeHidden(link) || link.closest("article") !== record || link.closest(chrome) ||
            genericListInteractionOwner(link) || genericListControlText(title) ||
            looksLikeFooterLink(title, url) || !genericListCardMaterialAfter(record, link)) return false;
        destinations.add(url);
        return true;
      }) && destinations.size >= 2;
    });
  }

  function listOwnedMediaSectionHeading(container, heading) {
    return listMediaSectionHeadingOwner(container.parentElement, heading);
  }

  function listMediaSectionHeadingOwner(owner, heading) {
    if (!owner || !owner.matches("div, section, article") || owner.matches("[role='main']") ||
        !owner.closest("main, [role='main'], article") ||
        owner.querySelector("pre, code, table, form, input, button, select, textarea, nav, [role='navigation'], [role='toolbar']")) return false;
    var headings = Array.from(owner.querySelectorAll("h1, h2, h3, h4, h5, h6")).filter(function(node) {
      return !listCardNodeHidden(node) && normalizeText(node.textContent);
    });
    if (headings.length < 2 || headings[0] !== heading || heading.closest("a[href]")) return false;
    var level = Number(heading.tagName.slice(1));
    if (!headings.every(function(node) {
      return node === heading || (!node.closest("a[href]") && Number(node.tagName.slice(1)) > level);
    })) return false;
    return genericListMediaRecord(owner);
  }

  function listMediaSectionHeadingLevel(heading) {
    if (!heading || !heading.matches("h3, h4, h5, h6") ||
        heading.closest("a[href], nav, header, footer, form, menu, [role='navigation'], [role='menu'], [role='toolbar'], [role='banner'], [role='contentinfo']")) return 2;
    for (var owner = heading.parentElement; owner && !owner.matches("main, [role='main'], body, html"); owner = owner.parentElement) {
      var leading = owner.querySelector("h1, h2, h3, h4, h5, h6");
      if (leading && leading !== heading && listMediaSectionHeadingOwner(owner, leading)) {
        return Number(heading.tagName.slice(1));
      }
    }
    return 2;
  }

  function listLinkedSectionHeading(node, root, items, primaryUrls) {
    if (!items || !items.length || node.closest("a[href], nav, header, footer, form, menu, [role='navigation'], [role='menu'], [role='toolbar']")) return false;
    var links = Array.from(node.querySelectorAll("a[href]"));
    var destinations = new Set();
    if (!links.length || !links.every(function(link) {
      var text = normalizeText(link.textContent);
      var url = materializedHttpUrl(link.getAttribute("href"));
      var samePage = url && url.split("#")[0] === location.href.split("#")[0];
      var target = samePage && new URL(url).hash.slice(1);
      var selfAnchor = target && (node.id === target || link.id === target);
      if (!text || !url || primaryUrls.has(listCanonicalKey(url)) || (samePage && !selfAnchor)) return false;
      if (genericListControlText(text) || looksLikeFooterLink(text, url)) return false;
      destinations.add(url);
      return true;
    }) || !destinations.size) return false;

    var remainder = node.cloneNode(true);
    remainder.querySelectorAll("a[href]").forEach(function(link) { link.remove(); });
    if (normalizeText(remainder.textContent).replace(/[\s\-–—|/·•&+,;:]+/g, "")) return false;

    for (var owner = node.parentElement; owner && !owner.matches("html, body"); owner = owner.parentElement) {
      var records = items.filter(function(item) {
        var source = item.sourceNode || item.card;
        return source && owner.contains(source) && !node.contains(source);
      });
      if (records.length >= 2) return true;
      if (owner === root || owner.matches("article, section, aside")) break;
    }
    return false;
  }

  function listCardHeaderTitles(root) {
    var titles = Array.from(root.querySelectorAll("h1, h2, h3, h4, [role='heading'], [itemprop~='headline'], [class*='title' i], [class*='headline' i]")).filter(function(node) {
      if (node.matches("h1, h2, h3, h4, [role='heading'], [itemprop~='headline']")) return true;
      var hints = (node.getAttribute("class") || "").replace(/([a-z\d])([A-Z])/g, "$1 $2");
      var text = normalizeText(node.textContent);
      return /(?:^|[\s_-])(?:title|headline)(?:$|[\s_-])/i.test(hints) && text.length >= minimumListTitleLength(text);
    });
    return titles.filter(function(node) {
      return !titles.some(function(other) { return other !== node && node.contains(other); });
    });
  }

  function unwrapListOwnedHeaders(root) {
    root.querySelectorAll("header").forEach(function(header) {
      if (header.matches("[role='banner'], [role='navigation'], [role='menu'], [role='toolbar']")) return;
      if (root.matches("main, [role='main']") && header.parentElement === root) {
        var pageHeadings = Array.from(root.querySelectorAll("h1")).filter(function(heading) {
          return !listCardNodeHidden(heading) && normalizeText(heading.textContent);
        });
        var pageHeading = pageHeadings.length === 1 && pageHeadings[0];
        if (pageHeading && header.contains(pageHeading) &&
            !pageHeading.closest("a, nav, form, button, article, aside, li, [role='navigation'], [role='button'], [role='complementary']")) {
          header.querySelectorAll("p").forEach(function(paragraph) {
            if (paragraph.closest("figure, blockquote, article, li, pre, code")) return;
            var text = normalizeText(paragraph.textContent);
            var links = Array.from(paragraph.querySelectorAll("a[href]"));
            var remainder = paragraph.cloneNode(true);
            remainder.querySelectorAll("a[href]").forEach(function(link) { link.remove(); });
            var accountControls = links.length && !normalizeText(remainder.textContent) && links.every(function(link) {
              var url = materializedHttpUrl(link.getAttribute("href"));
              return url && /\/(?:account|login|signin|register)\/?$/i.test(new URL(url).pathname) &&
                /^(?:account|account control|my account|log ?in|sign ?in|register)$/i.test(normalizeText(link.textContent));
            });
            var subscriptionControl = /^subscribe to (?:our |the )?newsletter(?: for updates)?[.!]?$/i.test(text);
            if (subscriptionControl || cookieNoticeText(text) ||
                genericListControlText(text) || accountControls) paragraph.remove();
            else paragraph.setAttribute("data-fetch-util-owned-header-prose", "");
          });
          Array.from(header.children).forEach(function(child) {
            if (child.matches("button") || (child.matches("a") &&
                (genericListControlText(normalizeText(child.textContent)) ||
                 /^edit (?:this )?page$/i.test(normalizeText(child.textContent))))) child.remove();
          });
          header.querySelectorAll("a[aria-label], a[title]").forEach(function(link) {
            var label = normalizeText(link.getAttribute("aria-label") || link.getAttribute("title"));
            if (/^edit (?:this )?page$/i.test(label)) link.remove();
          });
          header.replaceWith.apply(header, Array.from(header.childNodes));
          return;
        }
      }
      if (listOwnedHeadingContainer(header)) {
        header.replaceWith.apply(header, Array.from(header.childNodes));
        return;
      }
      var card = header.closest("article, li") || closestGenericListCard(header.parentElement);
      if (!card || card.contains(header) === false || card.closest("header, nav, footer, menu, [role='navigation'], [role='banner']")) return;
      var headings = listCardHeaderTitles(header);
      if (headings.length !== 1 || !normalizeText(headings[0].textContent)) return;
      var link = genericListStructuredCardLink(card);
      if (!link && card.matches("article, li") && !genericListPageContainer(card)) {
        var ownedHeadings = listCardHeaderTitles(card).filter(function(heading) {
          return heading.closest("article, li") === card;
        });
        if (ownedHeadings.length === 1) link = headings[0].closest("a[href]") || headings[0].querySelector("a[href]");
      }
      if (!link || !(header.contains(link) || link.contains(header))) return;
      var url = materializedHttpUrl(link.getAttribute("href"));
      if (!url || url.split("#")[0] === location.href.split("#")[0]) return;
      header.replaceWith.apply(header, Array.from(header.childNodes));
    });
  }
