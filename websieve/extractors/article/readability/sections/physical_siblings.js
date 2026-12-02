  function readerPhysicalSectionSource(source, clone, root) {
    if (!source || !clone || !root.contains(clone) || source.localName !== "section" ||
        clone.localName !== "section" || sourceOwnershipInChrome(source) ||
        source.closest("header, [role~='banner' i], [role~='dialog' i], [role~='toolbar' i], " +
          "[inert], details:not([open]), " + inactiveListPanelSelector()) ||
        elementVisuallyHidden(source)) return false;
    return normalizeText(source.getAttribute("role") || "").split(/\s+/).every(function(role) {
      return !/^(navigation|complementary|contentinfo|banner|dialog|toolbar|menu)$/i.test(role);
    });
  }

  function readerPhysicalSectionChrome(source) {
    var hints = [source.id, source.getAttribute("class"), source.getAttribute("role")].join(" ");
    if (/(?:^|[\s_-])(?:related|recommend(?:ed|ations?)?|sidebar|share|social|newsletter|subscribe|advert(?:isement|ising)?|promo|utility)(?:$|[\s_-])/i.test(hints)) return true;
    var heading = Array.from(source.querySelectorAll("h2, h3, h4")).find(function(node) {
      return !elementVisuallyHidden(node) && !node.closest("[inert], " + inactiveListPanelSelector());
    });
    var title = heading && normalizeText(heading.textContent || "");
    return !!title && (RELATED_SECTION_HEADING_PATTERN.test(title) || relatedRecordCollectionHeading(title));
  }

  function readerPhysicalSectionSnapshot(source, sourceClones) {
    var copied = sourceClones.get(source);
    var material = cleanClone(copied);
    if (readerPhysicalSectionChrome(source)) return null;
    material.querySelectorAll("[inert], " + inactiveListPanelSelector()).forEach(function(node) {
      node.remove();
    });
    prepareFallbackInlineProse(material);
    cleanupGenericArticleRoot(material);
    prepareFallbackInlineProse(material);
    cleanupFallbackArticleChrome(material);
    return normalizeText(material.textContent || "") || material.querySelector("img[src], picture, video, audio, svg") ?
      material.outerHTML : null;
  }

  function prepareReaderPhysicalSections(root, sourceClones, selectedOwner) {
    if (!root || !sourceClones || selectedOwner || articleRouteFocalContent()) return null;
    var mains = Array.from(document.querySelectorAll("main, [role~='main' i]")).filter(function(node) {
      return !elementVisuallyHidden(node) && !node.closest("[hidden], [inert], " + inactiveListPanelSelector());
    });
    if (mains.length !== 1) return null;
    var owner = mains[0];
    var ownerClone = sourceClones.get(owner);
    if (!ownerClone || !root.contains(ownerClone) || sourceOwnershipInChrome(owner) ||
        owner.closest("header, [role~='banner' i], [role~='dialog' i], [role~='toolbar' i], article") ||
        Array.from(owner.childNodes).some(function(node) {
          return node.nodeType === Node.TEXT_NODE && !!normalizeText(node.nodeValue);
        })) return null;

    var sections = Array.from(owner.children).filter(function(node) {
      return !elementVisuallyHidden(node) && !node.closest("[hidden], [inert], " + inactiveListPanelSelector());
    });
    if (sections.length < 3 || !sections.every(function(source) {
      var clone = sourceClones.get(source);
      return readerPhysicalSectionSource(source, clone, root) && clone.parentElement === ownerClone;
    })) return null;

    var headings = sections.flatMap(function(section) {
      return Array.from(section.querySelectorAll("h1, h2, h3, h4, h5, h6")).filter(function(node) {
        return !elementVisuallyHidden(node) && !node.closest("[inert], " + inactiveListPanelSelector());
      });
    });
    if (!headings.length || !sections.some(function(section) {
      return section.querySelector("a[href]");
    })) return null;

    var attribute = "data-fetchutil-reader-physical-section";
    while (root.querySelector("[" + attribute + "]")) attribute += "-owned";
    var snapshots = sections.map(function(source) { return readerPhysicalSectionSnapshot(source, sourceClones); });
    if (snapshots.filter(Boolean).length < 2) return null;
    var headingAttribute = "data-fetchutil-reader-physical-heading";
    while (root.querySelector("[" + headingAttribute + "]")) headingAttribute += "-owned";
    var headingSignatures = [];
    sections.forEach(function(section, sectionIndex) {
      section.querySelectorAll("h1").forEach(function(source) {
        var copy = sourceClones.get(source);
        if (!copy || !root.contains(copy) || elementVisuallyHidden(source) ||
            source.closest("[inert], details:not([open]), " + inactiveListPanelSelector())) return;
        copy.setAttribute(headingAttribute, String(headingSignatures.length));
        headingSignatures.push({ section: sectionIndex, signature: readabilityHeadingRoleSignature(copy) });
      });
    });
    sections.forEach(function(source, index) {
      sourceClones.get(source).setAttribute(attribute, String(index));
    });
    return { attribute: attribute, snapshots: snapshots, headingAttribute: headingAttribute, headingSignatures: headingSignatures };
  }

  function restoreReaderPhysicalSections(article, context) {
    if (!article || !article.content || !context) return article;
    var template = document.createElement("template");
    template.innerHTML = article.content;
    var nodes = Array.from(template.content.querySelectorAll("[" + context.attribute + "]"));
    var previous = -1;
    var parent = nodes.length && nodes[0].parentNode;
    var valid = nodes.length >= 2 && nodes.every(function(node) {
      var identity = node.getAttribute(context.attribute);
      var index = Number(identity);
      if (!/^(0|[1-9]\d*)$/.test(identity) || index <= previous || index >= context.snapshots.length ||
          node.parentNode !== parent) return false;
      previous = index;
      return true;
    });
    var inserted = false;
    var restoredSections = [];
    if (valid && nodes.length < context.snapshots.length) {
      var next = 0;
      nodes.forEach(function(node) {
        var index = Number(node.getAttribute(context.attribute));
        while (next < index) {
          if (context.snapshots[next]) {
            var restored = document.createElement("template");
            restored.innerHTML = context.snapshots[next];
            restoredSections.push(restored.content.firstElementChild);
            parent.insertBefore(restored.content, node);
            inserted = true;
          }
          next += 1;
        }
        next = index + 1;
      });
      var following = nodes[nodes.length - 1].nextSibling;
      while (next < context.snapshots.length) {
        if (context.snapshots[next]) {
          var trailing = document.createElement("template");
          trailing.innerHTML = context.snapshots[next];
          restoredSections.push(trailing.content.firstElementChild);
          parent.insertBefore(trailing.content, following);
          inserted = true;
        }
        next += 1;
      }
    }
    if (context.headingAttribute && context.headingSignatures) {
      var marked = Array.from(template.content.querySelectorAll("[" + context.headingAttribute + "]"));
      var counts = new Map();
      marked.forEach(function(node) {
        var id = node.getAttribute(context.headingAttribute);
        counts.set(id, (counts.get(id) || 0) + 1);
      });
      marked.forEach(function(node) {
        var id = node.getAttribute(context.headingAttribute);
        node.removeAttribute(context.headingAttribute);
        var index = Number(id);
        var witness = context.headingSignatures[index];
        var section = node.closest("[" + context.attribute + "]");
        if (!valid || !/^(0|[1-9]\d*)$/.test(id) || counts.get(id) !== 1 ||
            !witness || !section || section.getAttribute(context.attribute) !== String(witness.section) ||
            node.localName !== "h2" || readabilityHeadingRoleSignature(node) !== witness.signature) return;
        var restoredHeading = document.createElement("h1");
        Array.from(node.attributes).forEach(function(attribute) {
          restoredHeading.setAttribute(attribute.name, attribute.value);
        });
        while (node.firstChild) restoredHeading.appendChild(node.firstChild);
        node.replaceWith(restoredHeading);
      });
    }
    nodes.forEach(function(node) { node.removeAttribute(context.attribute); });
    if (inserted) {
      restoredSections.forEach(function(section) {
        section.before(" ");
        section.after(" ");
      });
      article.textContent = normalizeText(template.content.textContent || "");
      article.sourceOwnedPhysicalSections = true;
    }
    article.content = template.innerHTML;
    return article;
  }
