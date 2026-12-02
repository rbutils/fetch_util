  function readabilityDataTableInterfaces() {
    return "nav, aside, footer, form, button, [role='navigation'], [role='complementary'], " +
      "[role='dialog'], [role='menu'], [role='toolbar'], [role='button']";
  }

  function readabilityMappedDataTable(source, clone, sourceClones) {
    if (source.localName !== "table" || clone.localName !== "table" ||
        source.closest(readabilityDataTableInterfaces()) || elementSubtreeHidden(source) ||
        source.closest("pre, code, kbd, samp, details:not([open])") ||
        source.querySelector("table") || clone.querySelector("table")) return false;
    var rows = Array.from(clone.rows);
    if (!rows.length || rows[0].cells.length < 2 || !rows.some(function(row) {
      return Array.from(row.cells).some(function(cell) { return cell.localName === "td"; });
    })) return false;
    var headed = Array.from(rows[0].cells).every(function(cell) {
      return cell.localName === "th" && !!normalizeText(cell.textContent);
    });
    if (!headed && !readabilityMappedIndicatorTable(source, clone, sourceClones)) return false;

    var originals = Array.from(source.rows).filter(function(row) {
      var mapped = sourceClones.get(row);
      return mapped && clone.contains(mapped);
    });
    return originals.length === rows.length && originals.every(function(row, index) {
      var mapped = rows[index];
      if (sourceClones.get(row) !== mapped || row.cells.length !== mapped.cells.length) return false;
      return Array.from(row.cells).every(function(cell, column) {
        var retained = mapped.cells[column];
        if (sourceClones.get(cell) !== retained || cell.localName !== retained.localName ||
            !["rowspan", "colspan", "scope", "headers"].every(function(attribute) {
              return cell.getAttribute(attribute) === retained.getAttribute(attribute);
            })) return false;
        var walker = source.ownerDocument.createTreeWalker(cell, NodeFilter.SHOW_TEXT);
        var text = [];
        while (walker.nextNode()) {
          var part = sourceClones.get(walker.currentNode);
          if (!part || !retained.contains(part)) continue;
          if (part.nodeValue !== walker.currentNode.nodeValue) return false;
          text.push(walker.currentNode.nodeValue);
        }
        return text.join("") === retained.textContent;
      });
    });
  }

  function readabilityDataPublicationOwner(source, root, sourceClones, metadata, sourceIdentities) {
    var canonical = document.querySelectorAll("link[rel~='canonical' i][href]");
    if (canonical.length !== 1 || materializedHttpUrl(canonical[0].getAttribute("href")) !== location.href) return null;
    var headings = Array.from(document.querySelectorAll("h1")).filter(function(heading) {
      return !elementSubtreeHidden(heading) && !heading.closest("table, " + readabilityDataTableInterfaces());
    });
    if (headings.length !== 1) return null;
    var heading = headings[0];
    var title = normalizedHeadingText(heading);
    var identity = sourceIdentities.get(heading);
    var mappedHeading = sourceClones.get(heading);
    var declarations = [metadata && metadata.title, document.title].map(normalizeText);
    var titleMatches = declarations.every(function(value) {
      return value === title || (value.startsWith(title) && /^\s*[|·:–—-]\s*\S/u.test(value.substring(title.length)));
    });
    if (!title || !titleMatches || !identity || !identity.unique ||
        !mappedHeading || !root.contains(mappedHeading) ||
        !(heading.compareDocumentPosition(source) & Node.DOCUMENT_POSITION_FOLLOWING)) return null;
    for (var owner = source.parentElement; owner && owner !== document.body; owner = owner.parentElement) {
      if (!owner.contains(heading)) continue;
      var mappedOwner = sourceClones.get(owner);
      if (!/^(div|section|article|main)$/.test(owner.localName) || !mappedOwner || !root.contains(mappedOwner) ||
          owner.closest(readabilityDataTableInterfaces()) || elementSubtreeHidden(owner)) return null;
      var hasProse = Array.from(owner.querySelectorAll("p")).some(function(paragraph) {
        var mapped = sourceClones.get(paragraph);
        return mapped && mappedOwner.contains(mapped) && !paragraph.closest("table, " + readabilityDataTableInterfaces()) &&
          !elementSubtreeHidden(paragraph) && readerSectionParagraphNarrative(mapped);
      });
      return hasProse ? { source: owner, root: mappedOwner, sourceHeading: heading, heading: mappedHeading } : null;
    }
    return null;
  }

  function readabilityTitledTableContext(source, root, sourceClones, metadata) {
    var declarations = [metadata && metadata.title, document.title].map(normalizeText);
    for (var owner = source.parentElement; owner && owner !== document.body; owner = owner.parentElement) {
      if (!/^(div|section|article|main)$/.test(owner.localName) ||
          !owner.classList.contains("landing-page-container") ||
          owner.closest(readabilityDataTableInterfaces()) || elementSubtreeHidden(owner)) continue;
      var mappedOwner = sourceClones.get(owner);
      if (!mappedOwner || !root.contains(mappedOwner)) continue;
      var children = Array.from(owner.children);
      var first = children[0];
      if (!first || !first.classList.contains("landing-page-section") ||
          first.contains(source) || sourceClones.get(first) !== mappedOwner.firstElementChild) continue;
      var titles = Array.from(first.querySelectorAll("h1, h2")).filter(function(heading) {
        var mapped = sourceClones.get(heading);
        var text = normalizedHeadingText(heading);
        return text && heading.classList.contains("asset-name") && mapped &&
          mappedOwner.contains(mapped) && !elementSubtreeHidden(heading) &&
          !heading.closest(readabilityDataTableInterfaces()) && declarations.every(function(value) {
            return value === text || (value.startsWith(text) && /^\s*[|·:–—-]\s*\S/u.test(value.substring(text.length)));
          });
      });
      if (titles.length !== 1) continue;
      var prose = Array.from(first.querySelectorAll("p, div")).some(function(node) {
        var mapped = sourceClones.get(node);
        return mapped && mappedOwner.contains(mapped) && !node.contains(titles[0]) &&
          !node.closest(readabilityDataTableInterfaces()) && !elementSubtreeHidden(node) &&
          readerSectionParagraphNarrative(mapped);
      });
      if (!prose) continue;
      return mappedOwner;
    }
    return null;
  }

  function readabilityDataPublicationResources(root, sourceClones, publications, blocks) {
    var excluded = readabilityDataTableInterfaces() + ", pre, code, kbd, samp, details:not([open])";
    var owners = Array.from(publications.values());
    sourceClones.forEach(function(clone, source) {
      if (source.localName !== "div" || clone.localName !== "div" || !root.contains(clone) ||
          source.closest(excluded) || elementSubtreeHidden(source)) return;
      var owned = owners.some(function(publication) {
        return publication.source.contains(source) && publication.root.contains(clone);
      });
      if (owned && readabilityMappedLeadResources(source, clone, sourceClones, true)) blocks.add(clone);
    });
  }

  function readabilityMappedDataTableWrapper(source, clone, sourceClones, tables) {
    if (!clone || sourceClones.get(source) !== clone || source.localName !== clone.localName) return false;
    if (source.localName === "table") return tables.has(clone);
    var children = Array.from(source.children).filter(function(child) { return child.localName !== "script"; });
    if (source.localName !== "div" || source.closest(readabilityDataTableInterfaces()) || elementSubtreeHidden(source) ||
        children.length !== clone.children.length || Array.from(source.childNodes).some(function(node) {
          return node.nodeType === Node.TEXT_NODE && !!normalizeText(node.nodeValue);
        })) return false;
    if (!children.length) return Array.from(source.attributes).every(function(attribute) { return attribute.name === "class"; });
    return children.every(function(child, index) {
      return readabilityMappedDataTableWrapper(child, clone.children[index], sourceClones, tables);
    });
  }

  function preserveReadabilitySortableTableHeadings(entry, sourceClones) {
    Array.from(entry.source.rows[0].cells).forEach(function(cell) {
      if (cell.localName !== "th") return;
      var buttons = cell.querySelectorAll("button");
      if (buttons.length !== 1) return;
      var button = buttons[0];
      var mappedCell = sourceClones.get(cell);
      var mappedButton = sourceClones.get(button);
      var sortState = cell.getAttribute("aria-sort");
      var sortable = ["ascending", "descending", "none", "other"].includes(sortState) ||
        cell.classList.contains("forge-table-head__cell--sortable");
      if (!mappedCell || !mappedButton || !entry.clone.contains(mappedCell) ||
          !mappedCell.contains(mappedButton) || !sortable || elementSubtreeHidden(button) ||
          button.matches("[aria-expanded], [aria-haspopup], [aria-controls]") ||
          button.querySelector("a, button, input, select, textarea, [role='button']")) return;
      var text = normalizeText(mappedButton.textContent);
      if (!text || normalizeText(mappedCell.textContent) !== text ||
          (button.hasAttribute("aria-label") && normalizeText(button.getAttribute("aria-label")) !== text)) return;
      var walker = button.ownerDocument.createTreeWalker(button, NodeFilter.SHOW_TEXT);
      while (walker.nextNode()) {
        var part = walker.currentNode;
        var mapped = sourceClones.get(part);
        if (!mapped || !mappedButton.contains(mapped)) {
          if (part.parentElement && elementSubtreeHidden(part.parentElement)) continue;
          return;
        }
        if (mapped.nodeValue !== part.nodeValue) return;
      }
      var replacement = mappedButton.ownerDocument.createElement("span");
      while (mappedButton.firstChild) replacement.appendChild(mappedButton.firstChild);
      mappedButton.replaceWith(replacement);
    });
  }

  function readabilityVisibleDisclosureValues(owner, root, sourceClones, blocks) {
    owner.querySelectorAll("[aria-expanded='true']").forEach(function(trigger) {
      var panel = trigger.nextElementSibling;
      var mappedPanel = panel && sourceClones.get(panel);
      if (!panel || !mappedPanel || !root.contains(mappedPanel) || elementSubtreeHidden(panel) ||
          trigger.parentElement.children.length !== 2) return;
      panel.querySelectorAll("div").forEach(function(source) {
        var clone = sourceClones.get(source);
        if (!clone || !mappedPanel.contains(clone) || elementSubtreeHidden(source) ||
            source.closest("details:not([open]), [aria-hidden='true'], [inert], " + readabilityDataTableInterfaces())) return;
        var children = Array.from(source.children);
        if (children.length === 1 && children[0].localName === "p" &&
            sourceClones.get(children[0]) === clone.children[0] &&
            !source.querySelector(":not(p):not(a):not(span), [role], [tabindex], [hidden], [aria-hidden], [inert]") &&
            !Array.from(source.querySelectorAll("*")).some(elementSubtreeHidden) &&
            normalizeText(source.textContent) === normalizeText(clone.textContent) &&
            source.querySelector("a") &&
            Array.from(source.querySelectorAll("a")).every(function(link) {
              var mapped = sourceClones.get(link);
              return mapped && clone.contains(mapped) && link.getAttribute("href") === mapped.getAttribute("href") &&
                normalizeText(link.textContent) === normalizeText(mapped.textContent);
            }) && source.querySelectorAll("a").length === clone.querySelectorAll("a").length) {
          blocks.add(clone);
          return;
        }
        if (children.length !== 2 || children[0].localName !== "p" || children[1].localName !== "span" ||
            sourceClones.get(children[0]) !== clone.children[0] || sourceClones.get(children[1]) !== clone.children[1] ||
            source.querySelector("a, button, input, select, textarea, [role], [tabindex]") ||
            !normalizeText(children[0].textContent) || !normalizeText(children[1].textContent) ||
            !readabilityMappedPublicationHeaderText(source, clone, sourceClones)) return;
        blocks.add(clone);
      });
    });
  }

  function preserveReadabilityDataTableSelection(reader, root, sourceClones, metadata, sourceIdentities, headingRoles) {
    var tables = new WeakMap();
    var headings = new WeakSet();
    var blocks = new WeakSet();
    var publications = new Map();
    var selected = [];
    sourceClones.forEach(function(clone, source) {
      if (source.localName !== "table" || !root.contains(clone) ||
          !readabilityMappedDataTable(source, clone, sourceClones)) return;
      var publication = readabilityDataPublicationOwner(source, root, sourceClones, metadata, sourceIdentities);
      var context = publication ? publication.root : readabilityTitledTableContext(source, root, sourceClones, metadata);
      tables.set(clone, context || clone);
      if (context && !publication) {
        var contextSource = source;
        while (contextSource && sourceClones.get(contextSource) !== context) contextSource = contextSource.parentElement;
        if (contextSource) readabilityVisibleDisclosureValues(contextSource, root, sourceClones, blocks);
      }
      blocks.add(clone);
      selected.push({ source: source, clone: clone });
      if (publication) {
        publications.set(publication.source, publication);
        headings.add(publication.heading);
        headingRoles.set(publication.sourceHeading, readabilityHeadingRoleSignature(publication.heading));
      }
    });
    selected.forEach(function(entry) {
      preserveReadabilitySortableTableHeadings(entry, sourceClones);
      for (var parent = entry.source.parentElement; parent; parent = parent.parentElement) {
        var mapped = sourceClones.get(parent);
        if (!mapped || !root.contains(mapped) || !readabilityMappedDataTableWrapper(parent, mapped, sourceClones, tables)) break;
        blocks.add(mapped);
      }
    });
    readabilityDataPublicationResources(root, sourceClones, publications, blocks);
    publications.forEach(function(publication) {
      readabilityDataPublicationHeader(publication, sourceClones, sourceIdentities, blocks);
    });

    var setNodeTag = reader._setNodeTag;
    reader._setNodeTag = function(node, tag) {
      if (tag === "DIV" && node && node.localName === "table" && tables.has(node)) return node;
      return setNodeTag.apply(this, arguments);
    };
    var ancestors = reader._getNodeAncestors;
    reader._getNodeAncestors = function(node, maxDepth) {
      var result = ancestors.apply(this, arguments);
      if (typeof maxDepth !== "number" || !node || !node.closest) return result;
      var table = node.closest("table");
      var owner = table && tables.get(table);
      if (!owner || !root.contains(owner) || !owner.contains(node)) return result;
      return [owner].concat(result.filter(function(ancestor) {
        return ancestor !== owner && !owner.contains(ancestor);
      }));
    };
    var duplicateTitle = reader._headerDuplicatesTitle;
    reader._headerDuplicatesTitle = function(node) {
      return headings.has(node) ? false : duplicateTitle.apply(this, arguments);
    };
    return { blocks: blocks, publications: publications,
      leadSnapshots: readabilityTableLeadSnapshots(root, selected, sourceClones),
      indicatorSnapshots: readabilityIndicatorTableSnapshots(root, selected, sourceClones) };
  }
