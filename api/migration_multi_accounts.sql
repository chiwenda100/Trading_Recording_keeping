-- Back up the database before running this one-time migration.

ALTER TABLE trading_accounts
    ADD COLUMN account_name VARCHAR(100) NOT NULL DEFAULT 'Main Account' AFTER user_id,
    ADD COLUMN currency CHAR(3) NOT NULL DEFAULT 'USD' AFTER account_name,
    DROP INDEX trading_accounts_user_id_unique,
    ADD UNIQUE KEY trading_accounts_user_name_unique (user_id, account_name),
    ADD UNIQUE KEY trading_accounts_user_id_id_unique (user_id, id);

ALTER TABLE trades
    ADD COLUMN account_id BIGINT UNSIGNED NULL AFTER user_id;

UPDATE trades t
JOIN trading_accounts a ON a.user_id = t.user_id
SET t.account_id = a.id
WHERE t.account_id IS NULL;

ALTER TABLE trades
    MODIFY account_id BIGINT UNSIGNED NOT NULL,
    ADD KEY trades_account_date_index (user_id, account_id, trade_date, id),
    ADD UNIQUE KEY trades_user_account_id_unique (user_id, account_id, id),
    ADD CONSTRAINT trades_account_fk
        FOREIGN KEY (user_id, account_id)
        REFERENCES trading_accounts (user_id, id) ON DELETE CASCADE;

ALTER TABLE trading_analyses
    ADD COLUMN account_id BIGINT UNSIGNED NULL AFTER user_id;

UPDATE trading_analyses a
JOIN trades t ON t.id = a.trade_id AND t.user_id = a.user_id
SET a.account_id = t.account_id
WHERE a.account_id IS NULL;

ALTER TABLE trading_analyses
    MODIFY account_id BIGINT UNSIGNED NOT NULL,
    DROP FOREIGN KEY trading_analyses_trade_fk,
    ADD KEY trading_analyses_account_created_index (user_id, account_id, created_at, id),
    ADD CONSTRAINT trading_analyses_account_fk
        FOREIGN KEY (user_id, account_id)
        REFERENCES trading_accounts (user_id, id) ON DELETE CASCADE,
    ADD CONSTRAINT trading_analyses_trade_account_fk
        FOREIGN KEY (user_id, account_id, trade_id)
        REFERENCES trades (user_id, account_id, id) ON DELETE CASCADE;

ALTER TABLE cash_movements
    ADD COLUMN account_id BIGINT UNSIGNED NULL AFTER user_id;

UPDATE cash_movements c
JOIN trading_accounts a ON a.user_id = c.user_id
SET c.account_id = a.id
WHERE c.account_id IS NULL;

ALTER TABLE cash_movements
    MODIFY account_id BIGINT UNSIGNED NOT NULL,
    ADD KEY cash_movements_account_date_index (user_id, account_id, movement_date, id),
    ADD CONSTRAINT cash_movements_account_fk
        FOREIGN KEY (user_id, account_id)
        REFERENCES trading_accounts (user_id, id) ON DELETE CASCADE;
