# AI Invoice Processing

An n8n workflow that extracts structured data from text-based PDF invoices using OpenAI, verifies financial calculations with JavaScript, and stores accepted invoices in MySQL using a transactional stored procedure.

## Features

- Multipart PDF upload via HTTP POST.
- Strict JSON Schema extraction with GPT-4.1 mini.
- Currency-aware arithmetic, date checks, Polish NIP and German VAT ID checksum checks, and IBAN checksum/selected country length checks.
- Missing line VAT amounts calculated when sufficient data is available.
- Manual review for errors or warnings; unsupported tax ID jurisdictions are not automatically accepted.
- Transactional invoice, line item and processing-log persistence; duplicate detection by normalized seller tax ID and invoice number.
- UTF-8 (`utf8mb4`) for international text; parameterized SQL queries.

## Architecture

### n8n workflow screenshot

![AI Invoice Processing workflow in n8n](screenshots/workflow.png)

The screenshot shows the completed workflow, including the successful validation branch and the manual review branch.

```mermaid
flowchart TD
  A[POST PDF] --> B[Extract text from PDF]
  B --> C[OpenAI structured extraction]
  C --> D[JavaScript validation]
  D --> E{Valid?}
  E -->|Yes| F[MySQL save_invoice transaction]
  F --> G[Prepare response]
  G --> H[HTTP 201 or 409]
  E -->|No| I[Log manual review]
  I --> J[HTTP 422]
```

The `invoices` table holds invoice headers, `invoice_items` holds line items, and `invoice_processing_logs` holds validation outcomes and invoice payloads. The database unique key prevents duplicates. A duplicate is not overwritten or separately logged by the current procedure.

## Local setup (fresh installation)

Requirements: Docker with Compose, an OpenAI API key with model access, and a recent n8n version compatible with the exported node versions. The Compose file uses MySQL 8.4 and a configurable n8n image; pin your verified n8n image tag in `.env` before reproducible deployment.

```bash
cp .env.example .env
# Windows PowerShell: Copy-Item .env.example .env
# Replace the placeholder secrets in .env before startup.
docker compose up -d
```

Open <http://localhost:5679> and create the local n8n owner account. This port avoids conflicting with an existing n8n on port 5678. If you change `N8N_PORT`, use the corresponding URL throughout.

1. Import `workflow.json` through the n8n editor.
2. Create an OpenAI credential using your own API key and select it in **Message a model**.
3. Create a MySQL credential and select it in both **Save Invoice** and **Log Manual Review**:

   | Setting | Value |
   | --- | --- |
   | Host | `mysql` |
   | Port | `3306` |
   | Database | `MYSQL_DATABASE` from `.env` (default `invoice_processing`) |
   | User | `MYSQL_USER` from `.env` (default `invoice_user`) |
   | Password | `MYSQL_PASSWORD` from `.env` |
   | TLS | Off for this local Docker-only example |

4. Save the workflow. For a test request, click **Execute workflow** / **Listen for test event** immediately before sending it. For persistent use, publish/activate the workflow and use `/webhook/invoice-processing` instead of `/webhook-test/invoice-processing`.

MySQL initializes `database/schema.sql` automatically only on a fresh data volume. Compose creates a private service network; MySQL is not exposed on a host port. n8n itself uses its own default SQLite storage on a persistent volume. Do not remove the volumes if you need to keep existing data.

If you already have a working n8n and MySQL installation, you do not need to start this second stack. Use your existing workflow and credentials. The original development environment uses port 5678 and the MySQL hostname `invoice-mysql`.

## API examples

From the repository root, send a synthetic PDF as multipart field `data`:

```powershell
curl.exe -i -X POST "http://localhost:5679/webhook-test/invoice-processing" -F "data=@examples/invoice-valid.pdf;type=application/pdf"
```

For Bash/macOS/Linux use `curl` instead of `curl.exe`. Start the test listener again for each test request. Example identifiers are illustrative; real IDs may differ.

| Status | Example response | Meaning |
| --- | --- | --- |
| 201 | `{"status":"processed","invoice_id":1}` | Invoice persisted |
| 409 | `{"status":"duplicate","invoice_id":1}` | Existing invoice detected |
| 422 | `{"status":"manual_review","invoice":{...},"validation":{"valid":false,...},"processed_at":"..."}` | Manual review required |

For 422, the actual response includes the full extracted invoice, validation errors, warnings and calculated totals. Database or model errors may instead produce an execution error; a dedicated error-response path is not yet implemented.

## Test scenarios

Original development tests performed on 4 December 2026:

| Scenario | Observed outcome |
| --- | --- |
| Polish invoice with invalid identifiers | Manual review; processing log persisted |
| Valid Polish invoice | Invoice and all line items persisted; VAT calculated |
| Repeat valid Polish invoice | HTTP 409 with existing ID |
| Valid German invoice | HTTP 201; EUR, 19% VAT and German characters persisted |

The original PDFs were tested in the developer's n8n environment. Included PDFs are recreated synthetic examples, not copies of those originals; run the API tests again after a fresh installation. All names and identifiers are test data, not evidence of real registered entities or bank accounts. Do not use any sample account for payments.

Offline JavaScript checks (no API key or database required):

```bash
node tests/validator.test.js
```

## Scope and limitations

This is a portfolio MVP, not a certified accounting or payment system. Only text-based PDFs are supported (no OCR). Tax ID checks are limited to Polish NIP and German VAT IDs; other IDs are routed to review. IBAN checks cover general format, checksum and selected country lengths, not full national bank-account structure or actual account ownership. Financial checks assume line-based VAT and may flag legitimate invoices with discounts, unusual rounding, or other tax regimes. Extracted data may still contain AI errors. The workflow does not verify tax registration, legal invoice compliance, or actual bank accounts.

Before production: authenticate the webhook, add HTTPS, upload size/type limits, rate limits, privacy and retention controls, explicit error handling, secure database privileges, backups and monitoring. Agree on data processing terms before sending real invoices to an external AI provider. Never commit credentials, real invoices, database exports or execution history. Restrict access to processing logs and review responses, which contain invoice data.

## Repository structure

```text
workflow.json            # Sanitized n8n export
database/schema.sql      # Tables and transactional stored procedure
docker-compose.yml       # Local fresh-install stack
.env.example             # Environment template
.gitignore               # Protects secrets and non-sample PDFs
examples/                # Synthetic invoice fixtures
tests/validator.test.js  # Offline checks of the exported JavaScript
```

## Technologies

n8n · JavaScript · OpenAI Structured Outputs · MySQL 8.4 · SQL / JSON_TABLE · Docker Compose · REST / HTTP
