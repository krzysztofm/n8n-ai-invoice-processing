-- Fresh MySQL 8.4 database initialization. No invoice data.
SET NAMES utf8mb4 COLLATE utf8mb4_0900_ai_ci;

CREATE TABLE IF NOT EXISTS invoices (
    id BIGINT UNSIGNED AUTO_INCREMENT PRIMARY KEY,
    invoice_number VARCHAR(191) COLLATE utf8mb4_bin NOT NULL,
    issue_date DATE NOT NULL, sale_date DATE NULL, due_date DATE NULL,
    currency CHAR(3) NOT NULL,
    seller_name VARCHAR(255) NOT NULL, seller_address TEXT,
    seller_country_code CHAR(2), seller_tax_id VARCHAR(100), seller_email VARCHAR(255),
    seller_identity_key VARCHAR(191) COLLATE utf8mb4_bin NOT NULL,
    buyer_name VARCHAR(255) NOT NULL, buyer_address TEXT,
    buyer_country_code CHAR(2), buyer_tax_id VARCHAR(100), buyer_email VARCHAR(255),
    total_net DECIMAL(24,8) NOT NULL, total_vat DECIMAL(24,8) NOT NULL,
    total_gross DECIMAL(24,8) NOT NULL,
    payment_method VARCHAR(100), bank_account VARCHAR(100),
    bank_account_country_code CHAR(2), payment_status VARCHAR(100), payment_reference VARCHAR(255),
    created_at TIMESTAMP DEFAULT CURRENT_TIMESTAMP,
    updated_at TIMESTAMP DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP,
    UNIQUE KEY uq_invoice (seller_identity_key, invoice_number),
    INDEX idx_issue_date (issue_date), INDEX idx_seller_tax_id (seller_tax_id)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_0900_ai_ci;

CREATE TABLE IF NOT EXISTS invoice_items (
    id BIGINT UNSIGNED AUTO_INCREMENT PRIMARY KEY,
    invoice_id BIGINT UNSIGNED NOT NULL, position INT UNSIGNED NOT NULL,
    description TEXT, quantity DECIMAL(24,8), unit_price DECIMAL(24,8),
    vat_rate DECIMAL(8,4), vat_amount DECIMAL(24,8), tax_treatment VARCHAR(50),
    net_amount DECIMAL(24,8), gross_amount DECIMAL(24,8),
    UNIQUE KEY uq_invoice_position (invoice_id, position),
    CONSTRAINT fk_items_invoice FOREIGN KEY (invoice_id) REFERENCES invoices(id) ON DELETE CASCADE
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_0900_ai_ci;

CREATE TABLE IF NOT EXISTS invoice_processing_logs (
    id BIGINT UNSIGNED AUTO_INCREMENT PRIMARY KEY,
    invoice_id BIGINT UNSIGNED NULL, invoice_number VARCHAR(191), status VARCHAR(50) NOT NULL,
    errors JSON, warnings JSON, calculated_totals JSON, invoice_payload JSON,
    processed_at DATETIME(3) NOT NULL,
    INDEX idx_status (status), INDEX idx_processed_at (processed_at),
    CONSTRAINT fk_logs_invoice FOREIGN KEY (invoice_id) REFERENCES invoices(id) ON DELETE SET NULL
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_0900_ai_ci;

DROP PROCEDURE IF EXISTS save_invoice;
DELIMITER //
CREATE PROCEDURE save_invoice(
    IN p_invoice JSON,
    IN p_validation JSON,
    IN p_seller_identity_key VARCHAR(191) CHARACTER SET utf8mb4,
    IN p_processed_at DATETIME(3)
)
main: BEGIN
    DECLARE v_invoice_id BIGINT UNSIGNED;
    DECLARE v_duplicate BOOLEAN DEFAULT FALSE;
    DECLARE EXIT HANDLER FOR SQLEXCEPTION
    BEGIN
        ROLLBACK;
        RESIGNAL;
    END;
    IF COALESCE(JSON_UNQUOTE(JSON_EXTRACT(p_validation, '$.valid')), 'false') <> 'true' THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Invoice has not passed validation';
    END IF;
    START TRANSACTION;
    BEGIN
        DECLARE CONTINUE HANDLER FOR 1062 SET v_duplicate = TRUE;
        INSERT INTO invoices (
            invoice_number, issue_date, sale_date, due_date, currency,
            seller_name, seller_address, seller_country_code, seller_tax_id, seller_email, seller_identity_key,
            buyer_name, buyer_address, buyer_country_code, buyer_tax_id, buyer_email,
            total_net, total_vat, total_gross,
            payment_method, bank_account, bank_account_country_code, payment_status, payment_reference
        )
        SELECT j.invoice_number, j.issue_date, j.sale_date, j.due_date, j.currency,
            j.seller_name, j.seller_address, j.seller_country_code, j.seller_tax_id, j.seller_email, p_seller_identity_key,
            j.buyer_name, j.buyer_address, j.buyer_country_code, j.buyer_tax_id, j.buyer_email,
            j.total_net, j.total_vat, j.total_gross,
            j.payment_method, j.bank_account, j.bank_account_country_code, j.payment_status, j.payment_reference
        FROM JSON_TABLE(p_invoice, '$' COLUMNS (
            invoice_number VARCHAR(191) CHARACTER SET utf8mb4 PATH '$.invoice_number' ERROR ON EMPTY ERROR ON ERROR,
            issue_date DATE PATH '$.issue_date' ERROR ON EMPTY ERROR ON ERROR,
            sale_date DATE PATH '$.sale_date' NULL ON EMPTY ERROR ON ERROR,
            due_date DATE PATH '$.due_date' NULL ON EMPTY ERROR ON ERROR,
            currency CHAR(3) CHARACTER SET utf8mb4 PATH '$.currency' ERROR ON EMPTY ERROR ON ERROR,
            seller_name VARCHAR(255) CHARACTER SET utf8mb4 PATH '$.seller.name' ERROR ON EMPTY ERROR ON ERROR,
            seller_address TEXT CHARACTER SET utf8mb4 PATH '$.seller.address' NULL ON EMPTY ERROR ON ERROR,
            seller_country_code CHAR(2) CHARACTER SET utf8mb4 PATH '$.seller.country_code' NULL ON EMPTY ERROR ON ERROR,
            seller_tax_id VARCHAR(100) CHARACTER SET utf8mb4 PATH '$.seller.tax_id' NULL ON EMPTY ERROR ON ERROR,
            seller_email VARCHAR(255) CHARACTER SET utf8mb4 PATH '$.seller.email' NULL ON EMPTY ERROR ON ERROR,
            buyer_name VARCHAR(255) CHARACTER SET utf8mb4 PATH '$.buyer.name' ERROR ON EMPTY ERROR ON ERROR,
            buyer_address TEXT CHARACTER SET utf8mb4 PATH '$.buyer.address' NULL ON EMPTY ERROR ON ERROR,
            buyer_country_code CHAR(2) CHARACTER SET utf8mb4 PATH '$.buyer.country_code' NULL ON EMPTY ERROR ON ERROR,
            buyer_tax_id VARCHAR(100) CHARACTER SET utf8mb4 PATH '$.buyer.tax_id' NULL ON EMPTY ERROR ON ERROR,
            buyer_email VARCHAR(255) CHARACTER SET utf8mb4 PATH '$.buyer.email' NULL ON EMPTY ERROR ON ERROR,
            total_net DECIMAL(24,8) PATH '$.totals.net' ERROR ON EMPTY ERROR ON ERROR,
            total_vat DECIMAL(24,8) PATH '$.totals.vat' ERROR ON EMPTY ERROR ON ERROR,
            total_gross DECIMAL(24,8) PATH '$.totals.gross' ERROR ON EMPTY ERROR ON ERROR,
            payment_method VARCHAR(100) CHARACTER SET utf8mb4 PATH '$.payment.method' NULL ON EMPTY ERROR ON ERROR,
            bank_account VARCHAR(100) CHARACTER SET utf8mb4 PATH '$.payment.bank_account' NULL ON EMPTY ERROR ON ERROR,
            bank_account_country_code CHAR(2) CHARACTER SET utf8mb4 PATH '$.payment.bank_account_country_code' NULL ON EMPTY ERROR ON ERROR,
            payment_status VARCHAR(100) CHARACTER SET utf8mb4 PATH '$.payment.status' NULL ON EMPTY ERROR ON ERROR,
            payment_reference VARCHAR(255) CHARACTER SET utf8mb4 PATH '$.payment.reference' NULL ON EMPTY ERROR ON ERROR
        )) AS j;
    END;
    IF v_duplicate THEN
        ROLLBACK;
        SELECT 'duplicate' AS status, id AS invoice_id FROM invoices
        WHERE seller_identity_key = p_seller_identity_key
          AND invoice_number = JSON_UNQUOTE(JSON_EXTRACT(p_invoice, '$.invoice_number'));
        LEAVE main;
    END IF;
    SET v_invoice_id = LAST_INSERT_ID();
    INSERT INTO invoice_items (invoice_id, position, description, quantity, unit_price, vat_rate, vat_amount, tax_treatment, net_amount, gross_amount)
    SELECT v_invoice_id, j.item_position, j.description, j.quantity, j.unit_price, j.vat_rate, j.vat_amount, j.tax_treatment, j.net_amount, j.gross_amount
    FROM JSON_TABLE(p_invoice, '$.items[*]' COLUMNS (
        item_position FOR ORDINALITY,
        description TEXT CHARACTER SET utf8mb4 PATH '$.description' NULL ON EMPTY ERROR ON ERROR,
        quantity DECIMAL(24,8) PATH '$.quantity' NULL ON EMPTY ERROR ON ERROR,
        unit_price DECIMAL(24,8) PATH '$.unit_price' NULL ON EMPTY ERROR ON ERROR,
        vat_rate DECIMAL(8,4) PATH '$.vat_rate' NULL ON EMPTY ERROR ON ERROR,
        vat_amount DECIMAL(24,8) PATH '$.vat_amount' NULL ON EMPTY ERROR ON ERROR,
        tax_treatment VARCHAR(50) CHARACTER SET utf8mb4 PATH '$.tax_treatment' NULL ON EMPTY ERROR ON ERROR,
        net_amount DECIMAL(24,8) PATH '$.net_amount' NULL ON EMPTY ERROR ON ERROR,
        gross_amount DECIMAL(24,8) PATH '$.gross_amount' NULL ON EMPTY ERROR ON ERROR
    )) AS j;
    INSERT INTO invoice_processing_logs (invoice_id, invoice_number, status, errors, warnings, calculated_totals, invoice_payload, processed_at)
    VALUES (v_invoice_id, JSON_UNQUOTE(JSON_EXTRACT(p_invoice, '$.invoice_number')), 'processed',
        JSON_EXTRACT(p_validation, '$.errors'), JSON_EXTRACT(p_validation, '$.warnings'),
        JSON_EXTRACT(p_validation, '$.calculated_totals'), p_invoice, p_processed_at);
    COMMIT;
    SELECT 'processed' AS status, v_invoice_id AS invoice_id;
END //
DELIMITER ;
