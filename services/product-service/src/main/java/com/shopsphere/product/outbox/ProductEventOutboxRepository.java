package com.shopsphere.product.outbox;

import jakarta.persistence.LockModeType;
import java.time.Instant;
import java.util.List;
import org.springframework.data.domain.Pageable;
import org.springframework.data.jpa.repository.JpaRepository;
import org.springframework.data.jpa.repository.Lock;
import org.springframework.data.jpa.repository.Modifying;
import org.springframework.data.jpa.repository.Query;
import org.springframework.data.repository.query.Param;

public interface ProductEventOutboxRepository extends JpaRepository<ProductEventOutbox, java.util.UUID> {
    @Lock(LockModeType.PESSIMISTIC_WRITE)
    @Query("""
        select event from ProductEventOutbox event
        where event.publishedAt is null
          and (event.nextAttemptAt is null or event.nextAttemptAt <= :now)
        order by event.createdAt asc
        """)
    List<ProductEventOutbox> lockPending(@Param("now") Instant now, Pageable pageable);

    @Modifying
    @Query("delete from ProductEventOutbox event where event.publishedAt is not null and event.publishedAt < :cutoff")
    int deletePublishedBefore(@Param("cutoff") Instant cutoff);
}
