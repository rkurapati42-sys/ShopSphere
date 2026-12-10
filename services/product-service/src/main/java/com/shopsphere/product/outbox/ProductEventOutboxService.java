package com.shopsphere.product.outbox;

import com.shopsphere.product.events.ProductEvent;
import java.util.Locale;
import org.springframework.beans.factory.annotation.Value;
import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Propagation;
import org.springframework.transaction.annotation.Transactional;
import tools.jackson.databind.json.JsonMapper;

@Service
public class ProductEventOutboxService {
    private final ProductEventOutboxRepository repository;
    private final JsonMapper mapper;
    private final boolean enabled;

    public ProductEventOutboxService(
            ProductEventOutboxRepository repository,
            JsonMapper mapper,
            @Value("${shopsphere.messaging.enabled:true}") boolean enabled) {
        this.repository = repository;
        this.mapper = mapper;
        this.enabled = enabled;
    }

    @Transactional(propagation = Propagation.MANDATORY)
    public void record(ProductEvent event) {
        if (!enabled) {
            return;
        }
        try {
            String payload = mapper.writeValueAsString(event);
            String routingKey = "product." + event.eventType().toLowerCase(Locale.ROOT);
            repository.save(new ProductEventOutbox(
                event.eventId(), payload, routingKey, event.occurredAt()));
        } catch (Exception ex) {
            throw new IllegalStateException("Could not persist Product event in the transactional outbox", ex);
        }
    }
}
