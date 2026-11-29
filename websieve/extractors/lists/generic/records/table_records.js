  function listTableCellText(cell) {
    var text = normalizeText(cell.innerText || cell.textContent || "");
    if (text) return text;

    var labels = [];
    var nodes = [cell].concat(Array.prototype.slice.call(cell.querySelectorAll("[aria-label], [title], img[alt]")));
    nodes.forEach(function(node) {
      var label = normalizeText(node.getAttribute("aria-label") || node.getAttribute("title") || node.getAttribute("alt") || "");
      if (label && labels.indexOf(label) === -1) labels.push(label);
    });
    return labels.join(" ");
  }

  function listTableCellReferences(cell, title, primaryUrl, titleCell) {
    var links = Array.prototype.slice.call(cell.querySelectorAll("a[href]"));
    if (!links.some(function(link) {
      var url = materializedHttpUrl(link.getAttribute("href"));
      var label = listTableCellText(link);
      return url && label && (!titleCell || url !== primaryUrl || label !== title);
    })) return null;

    var clone = cell.cloneNode(true);
    var references = Array.prototype.map.call(clone.querySelectorAll("a[href]"), function(link) {
      var slot = clone.ownerDocument.createTextNode("");
      link.replaceWith(slot);
      return { slot: slot, link: link };
    });
    if (!normalizeText(clone.textContent)) return null;

    references.forEach(function(reference) {
      var link = reference.link;
      var label = listTableCellText(link);
      var url = materializedHttpUrl(link.getAttribute("href"));
      reference.slot.textContent = !label || (titleCell && label === title && url === primaryUrl) ? "" : markdownLink(label, url);
    });
    return normalizeText(clone.textContent);
  }

  function listTableRowDetail(row, title, logicalCells, references, readHeaders) {
    var cells = logicalCells || tableIndexCells(row);
    var cellsAreLogical = !!logicalCells;
    var table = row.closest && row.closest("table");
    var headers = table ? (readHeaders || tableIndexHeaders)(table) : [];
    var titleCellIndex = cells.findIndex(function(cell) {
      return cell && listTableCellText(cell).indexOf(title) !== -1;
    });
    var headerIndex = 0;
    return cells.map(function(cell, index) {
      if (!cell) return "";
      if (cellsAreLogical && index > 0 && cells[index - 1] === cell) return "";
      var label = headers[cellsAreLogical ? index : headerIndex] || "";
      if (!cellsAreLogical) headerIndex += tableIndexSpan(cell, "colSpan", "colspan");
      var value = listTableCellText(cell);
      if (genericListControlText(label) || genericListControlMetadataText(value)) return "";
      var titleIndex = value.indexOf(title);
      if (titleIndex !== -1) value = normalizeText(value.slice(0, titleIndex) + " " + value.slice(titleIndex + title.length));
      if (!value) return "";
      // Format references after title removal so a title cannot alter a destination URL.
      if (references) value = listTableCellReferences(cell, title, references.url, index === titleCellIndex) || value;

      return index !== titleCellIndex && label && label.toLowerCase() !== value.toLowerCase() ? label + ": " + value : value;
    }).filter(Boolean).join(" | ");
  }

  function structuredListTables(root) {
    var tables = Array.from(root.querySelectorAll("table"));
    if (root.matches && root.matches("table")) tables.unshift(root);
    return tables.filter(function(table) {
      if (table.querySelector("table") || elementVisuallyHidden(table) || table.closest("nav, aside, [role='navigation']")) return false;
      var headers = tableIndexHeaders(table);
      return headers.length >= 3 && !!tableIndexEvidence(table, headers);
    });
  }

  function structuredListTableItems(table) {
    var primaryColumn = tableIndexPrimaryColumn(table);
    var readTableHeaders = tableIndexHeaderReader();
    return tableIndexDataRows(table).map(function(dataRow) {
      var row = dataRow.row;
      if (row.closest("table") !== table || row.closest("thead, tfoot") || elementVisuallyHidden(row)) return null;
      var primary = tableIndexPrimaryLink(row, dataRow.cells, 2, primaryColumn, true);
      if (!primary) return null;
      var text = normalizeText(primary.link.textContent || primary.link.getAttribute("aria-label") || "");
      var detail = listTableRowDetail(row, text, dataRow.cells, null, readTableHeaders);
      var key = primary.url || "unlinked:" + text.toLowerCase() + "|href:" + primary.href;
      return {
        text: text, url: primary.url, detail: detail,
        rankScore: text.length + detail.length, card: row, sourceNode: row,
        tableCells: dataRow.cells, canonicalKey: key,
        dedupeKey: key + "|row:" + normalizeText(detail).toLowerCase()
      };
    }).filter(Boolean);
  }
