  function svgRepeatedChartLabels(svg) {
    if (!svgDeclaredImageName(svg)) return [];
    var groups = Array.from(svg.children).filter(function(node) { return node.localName === "g"; });
    if (groups.length < 2) return [];
    var labels = groups.map(function(group) {
      var marks = Array.from(group.children).filter(function(node) { return node.localName === "rect"; });
      if (marks.length !== 1) return "";
      var titles = Array.from(marks[0].children).filter(function(node) { return node.localName === "title"; });
      if (titles.length !== 1) return "";
      var value = normalizeText(titles[0].textContent || "");
      return /^[^:]+:\s*\d+(?:[.,]\d+)?%$/.test(value) ? value : "";
    });
    return labels.every(Boolean) ? labels : [];
  }
