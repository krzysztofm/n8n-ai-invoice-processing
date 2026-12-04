const assert = require('node:assert/strict');
const { readFileSync } = require('node:fs');
const { join } = require('node:path');
const workflow = JSON.parse(readFileSync(join(__dirname, '../workflow.json'), 'utf8'));
const code = workflow.nodes.find(n => n.name === 'Validate International Invoice').parameters.jsCode;
const validate = invoice => new Function('$input', code)({first: () => ({json: {output: [{content: [{text: structuredClone(invoice)}]}]}})})[0].json;
const fixtures = require('./fixtures.json');
for (const fixture of fixtures) {
  const result = validate(fixture.invoice);
  assert.equal(result.validation.valid, fixture.valid, JSON.stringify(result.validation));
  assert.deepEqual(result.validation.calculated_totals, fixture.invoice.totals);
  if (fixture.valid) assert.ok(result.invoice.items.every(x => Number.isFinite(x.vat_amount)));
  console.log(`PASS ${fixture.name}: ${result.status}`);
}
const response = workflow.nodes.find(n => n.name === 'Prepare Invoice Response').parameters.jsCode;
for (const status of ['processed', 'duplicate']) {
  const actual = new Function('$input', response)({all: () => [{json: [{status, invoice_id: 8}]}, {json: {affectedRows: 0}}]});
  assert.deepEqual(actual, [{json: {status, invoice_id: 8}}]);
  console.log(`PASS response: ${status}`);
}
