function MarkdownMaterializationOutput(input, targetRecord) {
  this.input = input;
  this.value = "";
  this.copiedThrough = 0;
  this.targetRecord = targetRecord && targetRecord.markdown === input ? targetRecord : null;
  this.targets = this.targetRecord ? this.targetRecord.targets : [];
  this.targetIndex = 0;
  this.mappedTargets = [];
}

MarkdownMaterializationOutput.prototype.flush = function(end) {
  while (this.targetIndex < this.targets.length && this.targets[this.targetIndex].offset < end) {
    var target = this.targets[this.targetIndex++];
    if (target.offset >= this.copiedThrough) {
      this.mappedTargets.push({ offset: this.value.length + target.offset - this.copiedThrough, declaration: target.declaration });
    }
  }
  if (end > this.copiedThrough) this.value += this.input.slice(this.copiedThrough, end);
  this.copiedThrough = end;
};

MarkdownMaterializationOutput.prototype.replace = function(start, end, replacement) {
  if (replacement === this.input.slice(start, end)) return;
  this.flush(start);
  while (this.targetIndex < this.targets.length && this.targets[this.targetIndex].offset <= end) this.targetIndex++;
  this.value += replacement;
  this.copiedThrough = end;
};

MarkdownMaterializationOutput.prototype.finish = function() {
  this.flush(this.input.length);
  while (this.targetIndex < this.targets.length && this.targets[this.targetIndex].offset === this.input.length) {
    var target = this.targets[this.targetIndex++];
    this.mappedTargets.push({ offset: this.value.length, declaration: target.declaration });
  }
  if (this.targetRecord) {
    this.targetRecord.markdown = this.value;
    this.targetRecord.targets = this.mappedTargets;
  }
  return this.value;
};
