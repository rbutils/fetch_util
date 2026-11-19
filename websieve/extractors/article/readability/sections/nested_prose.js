  function readerNestedProseSection(source, clone, owner, root) {
    if (!source || !clone || !owner || source.localName !== "section" ||
        clone.localName !== "section" || !root.contains(clone) ||
        source.closest("article") !== owner || sourceOwnershipInChrome(source) ||
        source.closest("header, footer, nav, aside, form, [inert], details:not([open]), " +
          VISIBLE_COMMENT_THREAD_SELECTOR + ", " + inactiveListPanelSelector()) ||
        commentRecordMarker(source) || elementVisuallyHidden(source) ||
        readerPhysicalSectionChrome(source)) return false;
    var roles = normalizeText(source.getAttribute("role") || "").split(/\s+/);
    return !roles.some(function(role) {
      return /^(navigation|complementary|contentinfo|banner|dialog|toolbar|menu|comment)$/i.test(role);
    });
  }

  function readerNestedProseSnapshot(source, clone) {
    var children = Array.from(source.children);
    if (children.length < 3 || !/^h[1-6]$/.test(children[0].localName) ||
        children.slice(1).some(function(child) { return child.localName !== "p"; }) ||
        Array.from(source.childNodes).some(function(node) {
          return node.nodeType === Node.TEXT_NODE && !!normalizeText(node.nodeValue);
        }) || source.querySelector("article, section, nav, aside, form, input, select, textarea, " +
          "details, iframe, object, embed, [inert], [role~='button' i], [role~='comment' i], " +
          VISIBLE_COMMENT_THREAD_SELECTOR + ", " + VISIBLE_COMMENT_RECORD_SELECTOR)) return null;
    if (Array.from(source.querySelectorAll("button")).some(function(button) {
      return !children[0].contains(button) || !!normalizeText(button.textContent || "") ||
        button.querySelector("a, img, picture, video, audio, input, select, textarea");
    })) return null;
    if (children.some(function(child) {
      return elementVisuallyHidden(child) || !normalizeText(child.textContent || "");
    })) return null;

    var visibleParagraphs = Array.from(clone.children).slice(1);
    var material = cleanClone(clone);
    var paragraphs = Array.from(material.children).slice(1);
    var sourceHeading = children[0];
    var heading = material.children[0];
    var sourceHeadingLinks = Array.from(sourceHeading.querySelectorAll("a[href]")).map(function(link) {
      return materializedHttpUrl(link.getAttribute("href"));
    });
    var headingLinks = heading && Array.from(heading.querySelectorAll("a[href]")).map(function(link) {
      return materializedHttpUrl(link.getAttribute("href"));
    });
    if (material.localName !== "section" || material.children.length !== children.length ||
        !heading || heading.localName !== sourceHeading.localName || heading.querySelector("button") ||
        normalizeText(heading.textContent || "") !== normalizeText(sourceHeading.textContent || "") ||
        JSON.stringify(sourceHeadingLinks) !== JSON.stringify(headingLinks) ||
        paragraphs.some(function(paragraph, index) {
          var visible = visibleParagraphs[index];
          return !visible || visible.localName !== "p" || paragraph.localName !== "p" ||
            !readerSectionParagraphNarrative(paragraph) || !articleMaterialPreserved(visible, paragraph);
        })) return null;
    return {
      html: material.outerHTML,
      text: normalizeText(material.textContent || ""),
      paragraphs: paragraphs.map(function(paragraph) { return normalizeText(paragraph.textContent || ""); })
    };
  }

  function readerNestedProsePeerParagraph(source) {
    return Array.from(source.children).filter(function(child) {
      return child.localName === "p" && !elementVisuallyHidden(child) && readerSectionParagraphNarrative(child);
    }).map(function(paragraph) {
      return normalizeText(paragraph.textContent || "");
    });
  }

  function readerNestedProsePeerMatches(peer, evidence) {
    if (!evidence || !evidence.length) return false;
    var paragraphs = Array.from(peer.querySelectorAll("p")).map(function(paragraph) {
      return normalizeText(paragraph.textContent || "");
    });
    return evidence.some(function(text) { return paragraphs.indexOf(text) !== -1; });
  }

  function prepareReaderNestedProseSections(root, sourceClones, sourceIdentities) {
    if (!root || !sourceClones || !sourceIdentities) return [];
    var groups = [];
    sourceClones.forEach(function(parentClone, parent) {
      if (!parent || parent.localName !== "section" || !parentClone || !root.contains(parentClone)) return;
      var owner = parent.closest("article");
      var ownerClone = owner && sourceClones.get(owner);
      if (!ownerClone || !root.contains(ownerClone) ||
          !readerNestedProseSection(parent, parentClone, owner, root)) return;
      var sections = Array.from(parent.children).filter(function(child) { return child.localName === "section"; });
      if (sections.length < 3) return;
      var last = sections[sections.length - 1];
      var lastClone = sourceClones.get(last);
      if (last !== parent.lastElementChild || !lastClone || lastClone.parentElement !== parentClone ||
          !readerNestedProseSection(last, lastClone, owner, root)) return;
      var following = parent.nextElementSibling;
      var followingClone = following && sourceClones.get(following);
      if (!followingClone || followingClone.parentElement !== parentClone.parentElement ||
          !readerNestedProseSection(following, followingClone, owner, root)) return;
      var target = readerNestedProseSnapshot(last, lastClone);
      var sourceParagraphs = Array.from(last.children).slice(1);
      if (!target || target.paragraphs.length !== sourceParagraphs.length ||
          target.paragraphs.some(function(text, index) {
            var source = sourceParagraphs[index];
            var identity = sourceIdentities.get(source);
            if (!identity || identity.visibleText !== text ||
                sourceClones.get(source) !== lastClone.children[index + 1]) return true;
            var matches = 0;
            sourceIdentities.forEach(function(candidate, paragraph) {
              if (paragraph.localName === "p" && owner.contains(paragraph) && candidate.visibleText === text) matches += 1;
            });
            return matches !== 1;
          })) return;
      var peerParagraphs = sections.map(function(section) {
        var clone = sourceClones.get(section);
        return clone && clone.parentElement === parentClone &&
          readerNestedProseSection(section, clone, owner, root) ? readerNestedProsePeerParagraph(section) : [];
      });
      if (peerParagraphs.slice(0, -1).filter(function(paragraphs) { return paragraphs.length; }).length < 2) return;
      var attribute = "data-fetchutil-reader-nested-prose";
      while (root.querySelector("[" + attribute + "]")) attribute += "-owned";
      parentClone.setAttribute(attribute, "parent");
      followingClone.setAttribute(attribute, "following");
      sections.forEach(function(section, index) {
        var clone = sourceClones.get(section);
        if (clone && clone.parentElement === parentClone) clone.setAttribute(attribute, String(index));
      });
      groups.push({ attribute: attribute, target: target, targetIndex: sections.length - 1, peerParagraphs: peerParagraphs });
    });
    return groups;
  }

  function restoreReaderNestedProseSections(article, groups) {
    if (!article || !article.content || !groups || !groups.length) return article;
    var template = document.createElement("template");
    template.innerHTML = article.content;
    var root = template.content;
    var changed = false;
    groups.forEach(function(group) {
      var nodes = Array.from(root.querySelectorAll("[" + group.attribute + "]"));
      var parents = nodes.filter(function(node) { return node.getAttribute(group.attribute) === "parent"; });
      var following = nodes.filter(function(node) { return node.getAttribute(group.attribute) === "following"; });
      var peers = nodes.filter(function(node) { return /^(0|[1-9]\d*)$/.test(node.getAttribute(group.attribute)); });
      var parent = parents[0];
      var after = following[0];
      var previous = -1;
      var aligned = parents.length === 1 && following.length === 1 && parent.localName === "section" &&
        after.localName === "section" && parent.nextElementSibling === after && peers.length >= 2 &&
        peers.every(function(peer) {
          var index = Number(peer.getAttribute(group.attribute));
          if (peer.parentElement !== parent || peer.localName !== "section" ||
              index <= previous || index >= group.targetIndex ||
              !readerNestedProsePeerMatches(peer, group.peerParagraphs[index])) return false;
          previous = index;
          return true;
        });
      if (aligned && !normalizeText(root.textContent || "").includes(group.target.text) &&
          group.target.paragraphs.every(function(text) {
            return !Array.from(root.querySelectorAll("p")).some(function(node) {
              return normalizeText(node.textContent || "") === text;
            });
          })) {
        var restored = document.createElement("template");
        restored.innerHTML = group.target.html;
        var section = restored.content.firstElementChild;
        if (section && section.localName === "section") {
          parent.appendChild(section);
          section.before(" ");
          section.after(" ");
          changed = true;
        }
      }
      nodes.forEach(function(node) { node.removeAttribute(group.attribute); });
    });
    if (changed) {
      article.content = template.innerHTML;
      article.textContent = normalizeText(root.textContent || "");
    } else {
      article.content = template.innerHTML;
    }
    return article;
  }
