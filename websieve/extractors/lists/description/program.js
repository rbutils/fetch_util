  function listDescriptionProgramPart(program, items) {
    if (program.closest("a[href], table, nav, form, button, menu, dialog, [role='navigation'], [role='menu'], [role='toolbar'], [role='dialog'], [role='button'], [role='tab'], [role='menuitem']")) return null;
    if ((items || []).some(function(item) {
      return [item.card, item.contentCard, item.sourceNode].some(function(owner) {
        return owner && owner.contains(program);
      });
    })) return null;
    var sourceClones = new Map();
    var clone = visibilityPrunedClone(program, document, sourceClones);
    restorePrunedNamedCodeTargets(program, sourceClones);
    var markdown = markdownFor(clone.outerHTML).trim();
    return markdown ? { node: program, markdown: markdown, descriptiveProgram: true } : null;
  }
