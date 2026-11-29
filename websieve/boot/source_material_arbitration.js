  function sourceMaterialBlocksListCandidate(content, candidate, metadata) {
    return sourceOwnedResourceOverviewRetained(content, candidate) ||
      sourceOwnedArticleProseListLoss(content, candidate) ||
      sourceOwnedRenderedDocumentListLoss(content, candidate) ||
      sourceOwnedTypedRuntimeDetailListLoss(content, candidate) ||
      listCandidateLosesArticleMaterial(content, candidate) ||
      listCandidateLosesArticleTableMaterial(content, candidate, metadata);
  }

  function sourceOwnedRenderedDocumentListLoss(content, candidate) {
    if (!content || !candidate || content.contentType !== "article" || candidate.contentType !== "list" ||
        !content.html) return false;
    var rendered = Array.from(document.querySelectorAll(".markdown-rendered, .markdown-body, [data-testid='readme-content']"))
      .filter(function(node) {
        return !elementSubtreeHidden(node) && !sourceOwnershipInChrome(node);
      });
    if (rendered.length !== 1) return false;
    var selected = document.createElement("div");
    selected.innerHTML = content.html;
    var selectedOwner = selected.querySelector(".markdown-rendered, .markdown-body, [data-testid='readme-content']");
    if (!selectedOwner) return false;
    var selectedItems = new Set(Array.from(selectedOwner.querySelectorAll("li")).map(function(item) {
      return normalizeText(item.textContent || "");
    }));
    var markdown = candidate.listArbitrationMarkdown == null ?
      candidate.markdown || candidate.textContent || "" : candidate.listArbitrationMarkdown;
    var candidateText = normalizeText(markdown
      .replace(/!\[([^\]]*)\]\([^)]+\)/g, "$1")
      .replace(/\[([^\]]*)\]\([^)]+\)/g, "$1")
      .replace(/[`*_~#>|]/g, " "));
    return Array.prototype.some.call(rendered[0].querySelectorAll("li"), function(item) {
      if (elementSubtreeHidden(item) || item.closest("nav, footer, aside, [role='navigation'], [role='menu']")) return false;
      var text = normalizeText(item.textContent || "");
      if (!text || !selectedItems.has(text)) return false;
      var linked = Array.prototype.reduce.call(item.querySelectorAll("a[href]"), function(total, link) {
        return total + textLength(link);
      }, 0);
      return linked < text.length * 0.5 && candidateText.indexOf(text) === -1;
    });
  }

  function productListLosesArticleMaterial(content, candidate, strongArticle, commerceLikePage, metadata) {
    return sourceOwnedArticleProseListLoss(content, candidate) ||
      listCandidateLosesArticleTableMaterial(content, candidate, metadata) ||
      (strongArticle && (!commerceLikePage || listCandidateLosesArticleMaterial(content, candidate)));
  }

  function sourceOwnedArticleProseListLoss(content, candidate) {
    if (!content || !candidate || content.contentType !== "article" || candidate.contentType !== "list" ||
        content.sourceOwnedFocalArticle !== true) return false;
    var source = content.sourceOwnedArticleBody;
    if (!source || source.ownerDocument !== document || !document.documentElement.contains(source) ||
        elementSubtreeHidden(source)) return false;

    var sourceParagraphs = new Set(Array.from(source.querySelectorAll("p")).filter(function(paragraph) {
      return !elementSubtreeHidden(paragraph);
    }).map(function(paragraph) { return normalizeText(paragraph.textContent || ""); }));
    var selected = document.createElement("div");
    selected.innerHTML = content.html || "";
    var paragraphs = Array.from(selected.querySelectorAll("p")).map(function(paragraph) {
      return normalizeText(paragraph.textContent || "");
    }).filter(function(text) { return text && sourceParagraphs.has(text); });
    var markdown = candidate.listArbitrationMarkdown == null ?
      candidate.markdown || candidate.textContent || "" : candidate.listArbitrationMarkdown;
    var text = normalizeText(markdown
      .replace(/!\[([^\]]*)\]\([^)]+\)/g, "$1")
      .replace(/\[([^\]]*)\]\([^)]+\)/g, "$1")
      .replace(/[`*_~#>|]/g, " "));
    var cursor = 0;
    return paragraphs.some(function(paragraph) {
      var index = text.indexOf(paragraph, cursor);
      if (index === -1) return true;
      cursor = index + paragraph.length;
      return false;
    });
  }
