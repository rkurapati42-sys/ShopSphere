package com.shopsphere.search.messaging;

import com.fasterxml.jackson.databind.ObjectMapper;
import com.shopsphere.search.model.SearchProduct;
import com.shopsphere.search.repository.SearchProductRepository;
import org.slf4j.Logger;
import org.slf4j.LoggerFactory;
import org.springframework.amqp.core.Message;
import org.springframework.amqp.rabbit.annotation.RabbitListener;
import org.springframework.stereotype.Component;
import org.springframework.transaction.annotation.Transactional;
import java.time.Instant;

@Component
public class ProductEventListener {
    private static final Logger log=LoggerFactory.getLogger(ProductEventListener.class);
    private final ObjectMapper mapper;
    private final SearchProductRepository repository;
    public ProductEventListener(ObjectMapper mapper, SearchProductRepository repository){
        this.mapper=mapper; this.repository=repository;
    }
    @RabbitListener(queues=RabbitTopology.QUEUE)
    @Transactional
    public void consume(Message message) throws Exception {
        ProductEvent event=mapper.readValue(message.getBody(),ProductEvent.class);
        if(event.productId()==null || event.eventType()==null) throw new IllegalArgumentException("Invalid product event");
        SearchProduct current=repository.findById(event.productId()).orElse(null);
        if(current!=null && current.getSourceUpdatedAt()!=null &&
           event.occurredAt()!=null && current.getSourceUpdatedAt().isAfter(event.occurredAt())) {
            log.info("Ignoring stale event {} for product {}",event.eventId(),event.productId());
            return;
        }
        Instant updated=event.occurredAt()==null?Instant.now():event.occurredAt();
        repository.save(new SearchProduct(event.productId(),event.name(),event.description(),
            event.price(),event.category(),event.stock(),event.active(),updated));
        log.info("Indexed product {} from event {}",event.productId(),event.eventId());
    }
}