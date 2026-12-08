package com.shopsphere.product.events;

import java.math.BigDecimal;
import java.time.Instant;
import java.util.UUID;

public record ProductEvent(
    UUID eventId,
    String eventType,
    Instant occurredAt,
    Long productId,
    String name,
    String description,
    BigDecimal price,
    String category,
    Integer stock,
    boolean active
) {
    public static ProductEvent from(String type, com.shopsphere.product.entity.Product p) {
        return new ProductEvent(UUID.randomUUID(), type, Instant.now(), p.getId(),
            p.getName(), p.getDescription(), p.getPrice(), p.getCategory(), p.getStock(), p.isActive());
    }
}