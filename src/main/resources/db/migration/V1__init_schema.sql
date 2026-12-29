-- 1. Estabelecimentos (SaaS / multi-tenant)
CREATE TABLE tenants (
                         id              UUID PRIMARY KEY DEFAULT gen_random_uuid(),
                         name            VARCHAR(120) NOT NULL,
                         document        VARCHAR(20) UNIQUE,
                         active          BOOLEAN NOT NULL DEFAULT TRUE,
                         created_at      TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

-- 2. Usuários e perfis (OWNER, ATTENDANT, COURIER)
CREATE TABLE users (
                       id              UUID PRIMARY KEY DEFAULT gen_random_uuid(),
                       tenant_id       UUID NOT NULL REFERENCES tenants(id),
                       name            VARCHAR(120) NOT NULL,
                       email           VARCHAR(160) NOT NULL,
                       password_hash   VARCHAR(255) NOT NULL,
                       role            VARCHAR(20) NOT NULL CHECK (role IN ('OWNER', 'ATTENDANT', 'COURIER')),
                       active          BOOLEAN NOT NULL DEFAULT TRUE,
                       created_at      TIMESTAMPTZ NOT NULL DEFAULT NOW(),
                       UNIQUE (tenant_id, email)
);

-- 3. Produto base (sempre em unidade mínima)
CREATE TABLE products (
                          id                  UUID PRIMARY KEY DEFAULT gen_random_uuid(),
                          tenant_id           UUID NOT NULL REFERENCES tenants(id),
                          sku                 VARCHAR(50) NOT NULL,
                          barcode             VARCHAR(64),
                          name                VARCHAR(160) NOT NULL,
                          base_unit           VARCHAR(20) NOT NULL, -- UN, ML, KG
                          track_returnable    BOOLEAN NOT NULL DEFAULT FALSE,
                          active              BOOLEAN NOT NULL DEFAULT TRUE,
                          created_at          TIMESTAMPTZ NOT NULL DEFAULT NOW(),
                          UNIQUE (tenant_id, sku)
);

-- 4. Embalagens vendáveis (unidade, sixpack, fardo, caixa)
CREATE TABLE product_packagings (
                                    id                  UUID PRIMARY KEY DEFAULT gen_random_uuid(),
                                    tenant_id           UUID NOT NULL REFERENCES tenants(id),
                                    product_id          UUID NOT NULL REFERENCES products(id),
                                    label               VARCHAR(40) NOT NULL,
                                    units_per_pack      INTEGER NOT NULL CHECK (units_per_pack > 0),
                                    unit_price_cents    BIGINT NOT NULL CHECK (unit_price_cents >= 0),
                                    is_default_sale     BOOLEAN NOT NULL DEFAULT FALSE,
                                    UNIQUE (tenant_id, product_id, label)
);

-- 5. Saldo atual consolidado (com bloqueio otimista)
CREATE TABLE inventory_balances (
                                    tenant_id           UUID NOT NULL REFERENCES tenants(id),
                                    product_id          UUID NOT NULL REFERENCES products(id),
                                    base_qty            INTEGER NOT NULL DEFAULT 0,
                                    reserved_qty        INTEGER NOT NULL DEFAULT 0 CHECK (reserved_qty >= 0),
                                    version             BIGINT NOT NULL DEFAULT 0,
                                    updated_at          TIMESTAMPTZ NOT NULL DEFAULT NOW(),
                                    PRIMARY KEY (tenant_id, product_id)
);

-- 6. Ledger de movimentação (auditoria)
CREATE TABLE inventory_movements (
                                     id                  UUID PRIMARY KEY DEFAULT gen_random_uuid(),
                                     tenant_id           UUID NOT NULL REFERENCES tenants(id),
                                     product_id          UUID NOT NULL REFERENCES products(id),
                                     packaging_id        UUID REFERENCES product_packagings(id),
                                     movement_type       VARCHAR(24) NOT NULL CHECK (
                                         movement_type IN ('PURCHASE', 'SALE', 'PACK_OPEN', 'ADJUSTMENT_IN', 'ADJUSTMENT_OUT', 'RETURN')
                                         ),
                                     pack_qty            INTEGER,
                                     base_delta          INTEGER NOT NULL,
                                     order_id            UUID,
                                     user_id             UUID NOT NULL REFERENCES users(id),
                                     reason              VARCHAR(240),
                                     created_at          TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

-- 7. Clientes e vasilhames / consignação
CREATE TABLE customers (
                           id                  UUID PRIMARY KEY DEFAULT gen_random_uuid(),
                           tenant_id           UUID NOT NULL REFERENCES tenants(id),
                           name                VARCHAR(140) NOT NULL,
                           phone               VARCHAR(30),
                           address_line        VARCHAR(240),
                           credit_limit_cents  BIGINT NOT NULL DEFAULT 0,
                           created_at          TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE TABLE customer_returnables (
                                      tenant_id           UUID NOT NULL REFERENCES tenants(id),
                                      customer_id         UUID NOT NULL REFERENCES customers(id),
                                      product_id          UUID NOT NULL REFERENCES products(id),
                                      balance_qty         INTEGER NOT NULL DEFAULT 0,
                                      PRIMARY KEY (tenant_id, customer_id, product_id)
);

-- 8. Pedidos e itens
CREATE TABLE orders (
                        id                  UUID PRIMARY KEY DEFAULT gen_random_uuid(),
                        tenant_id           UUID NOT NULL REFERENCES tenants(id),
                        code                BIGINT NOT NULL,
                        channel             VARCHAR(20) NOT NULL CHECK (channel IN ('COUNTER', 'WHATSAPP', 'CATALOG', 'DELIVERY')),
                        status              VARCHAR(20) NOT NULL CHECK (
                            status IN ('PENDING', 'PREPARING', 'OUT_FOR_DELIVERY', 'DELIVERED', 'CANCELLED')
                            ),
                        customer_id         UUID REFERENCES customers(id),
                        courier_id          UUID REFERENCES users(id),
                        subtotal_cents      BIGINT NOT NULL DEFAULT 0,
                        delivery_fee_cents  BIGINT NOT NULL DEFAULT 0,
                        discount_cents      BIGINT NOT NULL DEFAULT 0,
                        total_cents         BIGINT NOT NULL DEFAULT 0,
                        payment_method      VARCHAR(24) NOT NULL,
                        change_for_cents    BIGINT,
                        idempotency_key     VARCHAR(100),
                        created_at          TIMESTAMPTZ NOT NULL DEFAULT NOW(),
                        UNIQUE (tenant_id, code),
                        UNIQUE (tenant_id, idempotency_key)
);

CREATE TABLE order_items (
                             id                  UUID PRIMARY KEY DEFAULT gen_random_uuid(),
                             tenant_id           UUID NOT NULL REFERENCES tenants(id),
                             order_id            UUID NOT NULL REFERENCES orders(id) ON DELETE CASCADE,
                             product_id          UUID NOT NULL REFERENCES products(id),
                             packaging_id        UUID NOT NULL REFERENCES product_packagings(id),
                             pack_qty            INTEGER NOT NULL CHECK (pack_qty > 0),
                             units_per_pack      INTEGER NOT NULL,
                             base_qty_deducted   INTEGER NOT NULL,
                             unit_price_cents    BIGINT NOT NULL,
                             line_total_cents    BIGINT NOT NULL
);

CREATE INDEX idx_movements_tenant_product_date
    ON inventory_movements (tenant_id, product_id, created_at DESC);

CREATE INDEX idx_orders_tenant_status_date
    ON orders (tenant_id, status, created_at DESC);