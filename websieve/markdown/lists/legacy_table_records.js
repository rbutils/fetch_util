function legacyListTableRecordVisible(node) {
  return node && !listCardNodeHidden(node) && !listNodeWithinClosedDisclosure(node);
}

function legacyListTableRecordGroup(title, credit, body) {
  if (!title.matches("b, strong") || title.closest("a[href]") || title.querySelector("a[href]") ||
      !credit.matches("small") || !body.matches("table")) return null;
  if (![title, credit, body].every(legacyListTableRecordVisible)) return null;
  if (![title, credit, body].every(function(node) { return normalizeText(node.textContent || ""); })) return null;
  return { title: title, credit: credit, body: body };
}

function legacyListTableRecordsInCell(cell) {
  var excluded = "nav, header, footer, aside, form, button, menu, dialog, " +
    "[role='navigation'], [role='menu'], [role='toolbar'], [role='dialog'], " +
    "[role='button'], [role='tab'], [role='grid'], [role='treegrid']";
  if (cell.closest(excluded) || !legacyListTableRecordVisible(cell)) return [];
  var table = cell.closest("table");
  if (!table || table.querySelector("th, caption") || table.matches("[role='grid'], [role='treegrid']")) return [];

  var nodes = Array.from(cell.childNodes).filter(function(node) {
    return node.nodeType !== Node.COMMENT_NODE &&
      !(node.nodeType === Node.TEXT_NODE && !normalizeText(node.nodeValue || "")) &&
      !(node.nodeType === Node.ELEMENT_NODE && node.tagName === "BR");
  });
  var records = [];
  for (var index = 0; index + 2 < nodes.length; index++) {
    var group = nodes.slice(index, index + 3);
    if (!group.every(function(node) { return node.nodeType === Node.ELEMENT_NODE; })) continue;
    var record = legacyListTableRecordGroup(group[0], group[1], group[2]);
    if (!record) continue;
    records.push(record);
    index += 2;
  }
  return records.length >= 2 ? records : [];
}

function legacyListTableRecordOwns(record, node) {
  return !!record && !!node && [record.title, record.credit, record.body].some(function(owner) {
    return owner === node || owner.contains(node);
  });
}

function listLegacyTableRecordOwns(items, node) {
  return (items || []).some(function(item) {
    return legacyListTableRecordOwns(item.sourceOrderedLegacyTableRecord, node);
  });
}

function listLegacyTableRecordItem(record) {
  var title = normalizeText(record.title.textContent || "");
  return {
    text: title,
    url: "",
    detail: "",
    rankScore: title.length,
    sourceNode: record.title,
    sourceOrderedLegacyTableRecord: record
  };
}

function listLegacyTablePeerContext(item, records, selectedSources) {
  var card = item.card, source = item.sourceNode;
  if (!card || !card.matches("tr") || !source || !card.contains(source) ||
      !records.some(function(record) { return card.contains(record.title); })) return item;
  var cell = source.closest("td, th");
  if (!cell || cell.parentElement !== card ||
      records.some(function(record) { return cell.contains(record.title); })) return item;

  var context = cell.cloneNode(true);
  var selectedCopies = selectedSources.map(function(selected) {
    if (!cell.contains(selected)) return;
    return listClonedCardNode(cell, context, selected);
  }).filter(Boolean);
  pruneListCardVisibility(cell, context);
  selectedCopies.forEach(function(copy) { copy.remove(); });
  pruneClosedMarkdownDisclosures(context);
  var detail = listTextWithReferences(context, true);
  var sanitized = Object.assign({}, item, {
    detail: detail, tableReferenceDetail: detail, sourceOwnedLegacyPeerContext: true,
    category: "", contextHeading: "", contextHeadingNode: null,
    summary: "", author: "", time: "", score: "", replyCount: "", community: "",
    image: "", caption: "", contentCard: null, supplementalCard: null
  });
  return sanitized;
}

function listItemsWithLegacyTableRecords(root, items) {
  var cells = Array.from(root.querySelectorAll("td"));
  if (root.matches("td")) cells.unshift(root);
  var records = cells.reduce(function(found, cell) {
    return found.concat(legacyListTableRecordsInCell(cell));
  }, []);
  if (!records.length) return items;
  var retained = items.filter(function(item) {
    return !records.some(function(record) { return legacyListTableRecordOwns(record, item.sourceNode); });
  });
  var selectedSources = retained.map(function(item) { return item.sourceNode; }).filter(Boolean);
  var peerContextOwners = new Set();
  retained = retained.map(function(item) {
    var sanitized = listLegacyTablePeerContext(item, records, selectedSources);
    if (!sanitized.sourceOwnedLegacyPeerContext) return sanitized;
    var cell = item.sourceNode.closest("td, th");
    if (peerContextOwners.has(cell)) sanitized.detail = sanitized.tableReferenceDetail = "";
    else peerContextOwners.add(cell);
    return sanitized;
  });
  return retained.concat(records.map(listLegacyTableRecordItem)).sort(function(left, right) {
    var first = left.orderNode || left.sourceNode || left.card;
    var second = right.orderNode || right.sourceNode || right.card;
    if (!first || !second || first === second) return 0;
    var position = first.compareDocumentPosition(second);
    return position & Node.DOCUMENT_POSITION_FOLLOWING ? -1 :
      position & Node.DOCUMENT_POSITION_PRECEDING ? 1 : 0;
  });
}

function legacyListTableRecordMarkdown(record) {
  var container = document.createElement("div");
  [record.title, record.credit, record.body].forEach(function(node) {
    var clone = node.cloneNode(true);
    pruneListCardVisibility(node, clone);
    pruneClosedMarkdownDisclosures(clone);
    container.appendChild(clone);
  });
  container.insertBefore(document.createElement("br"), container.children[1]);
  return markdownFor(listHtmlWithoutUnsafeDestinations(container), false, false, true, null, true).trim();
}
