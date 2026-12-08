package com.shopsphere.search.messaging;

import java.math.BigDecimal;
import java.time.Instant;
import java.util.UUID;

public record ProductEvent(UUID eventId, String eventType, Instant occurredAt, Long productId,
    String name, String description, BigDecimal price, String category, Integer stock, boolean active) {}