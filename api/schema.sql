CREATE TABLE IF NOT EXISTS trading_accounts (
    id BIGINT UNSIGNED NOT NULL AUTO_INCREMENT,
    user_id BIGINT UNSIGNED NOT NULL,
    account_name VARCHAR(100) NOT NULL,
    currency CHAR(3) NOT NULL DEFAULT 'USD',
    starting_balance DECIMAL(20, 2) NOT NULL,
    created_at TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP,
    PRIMARY KEY (id),
    UNIQUE KEY trading_accounts_user_name_unique (user_id, account_name),
    UNIQUE KEY trading_accounts_user_id_id_unique (user_id, id),
    CONSTRAINT trading_accounts_user_fk
        FOREIGN KEY (user_id) REFERENCES users (id) ON DELETE CASCADE
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

CREATE TABLE IF NOT EXISTS trades (
    id BIGINT UNSIGNED NOT NULL AUTO_INCREMENT,
    user_id BIGINT UNSIGNED NOT NULL,
    account_id BIGINT UNSIGNED NOT NULL,
    asset VARCHAR(100) NOT NULL,
    trade_date DATE NOT NULL,
    trade_type ENUM('Buy', 'Sell') NOT NULL,
    volume DECIMAL(20, 8) NOT NULL,
    entry_price DECIMAL(20, 8) NOT NULL,
    stop_loss_price DECIMAL(20, 8) NOT NULL,
    take_profit_price DECIMAL(20, 8) NOT NULL,
    realized_pnl DECIMAL(20, 2) NOT NULL,
    created_at TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP,
    PRIMARY KEY (id),
    KEY trades_user_date_index (user_id, trade_date, id),
    KEY trades_account_date_index (user_id, account_id, trade_date, id),
    UNIQUE KEY trades_user_account_id_unique (user_id, account_id, id),
    CONSTRAINT trades_user_fk
        FOREIGN KEY (user_id) REFERENCES users (id) ON DELETE CASCADE,
    CONSTRAINT trades_account_fk
        FOREIGN KEY (user_id, account_id)
        REFERENCES trading_accounts (user_id, id) ON DELETE CASCADE
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

CREATE TABLE IF NOT EXISTS trading_analyses (
    id BIGINT UNSIGNED NOT NULL AUTO_INCREMENT,
    user_id BIGINT UNSIGNED NOT NULL,
    account_id BIGINT UNSIGNED NOT NULL,
    trade_id BIGINT UNSIGNED NOT NULL,
    higher_image_path VARCHAR(255) NOT NULL,
    higher_description TEXT NOT NULL,
    middle_image_path VARCHAR(255) NOT NULL,
    middle_description TEXT NOT NULL,
    lower_image_path VARCHAR(255) NOT NULL,
    lower_description TEXT NOT NULL,
    created_at TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP,
    PRIMARY KEY (id),
    KEY trading_analyses_user_created_index (user_id, created_at, id),
    KEY trading_analyses_account_created_index (user_id, account_id, created_at, id),
    KEY trading_analyses_trade_index (trade_id),
    CONSTRAINT trading_analyses_user_fk
        FOREIGN KEY (user_id) REFERENCES users (id) ON DELETE CASCADE,
    CONSTRAINT trading_analyses_account_fk
        FOREIGN KEY (user_id, account_id)
        REFERENCES trading_accounts (user_id, id) ON DELETE CASCADE,
    CONSTRAINT trading_analyses_trade_account_fk
        FOREIGN KEY (user_id, account_id, trade_id)
        REFERENCES trades (user_id, account_id, id) ON DELETE CASCADE
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

CREATE TABLE IF NOT EXISTS cash_movements (
    id BIGINT UNSIGNED NOT NULL AUTO_INCREMENT,
    user_id BIGINT UNSIGNED NOT NULL,
    account_id BIGINT UNSIGNED NOT NULL,
    movement_type ENUM('Deposit', 'Withdrawal') NOT NULL,
    amount DECIMAL(20, 2) NOT NULL,
    movement_date DATE NOT NULL,
    note VARCHAR(255) NULL,
    created_at TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP,
    PRIMARY KEY (id),
    KEY cash_movements_user_date_index (user_id, movement_date, id),
    KEY cash_movements_account_date_index (user_id, account_id, movement_date, id),
    CONSTRAINT cash_movements_user_fk
        FOREIGN KEY (user_id) REFERENCES users (id) ON DELETE CASCADE,
    CONSTRAINT cash_movements_account_fk
        FOREIGN KEY (user_id, account_id)
        REFERENCES trading_accounts (user_id, id) ON DELETE CASCADE
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;
