package com.shopsphere.product.controller;

import com.shopsphere.product.dto.ProductRequest;
import com.shopsphere.product.entity.Product;
import com.shopsphere.product.events.ProductEvent;
import com.shopsphere.product.repository.ProductRepository;
import jakarta.validation.Valid;
import com.shopsphere.product.outbox.ProductEventOutboxService;
import org.springframework.http.HttpStatus;
import org.springframework.http.ResponseEntity;
import org.springframework.transaction.annotation.Transactional;
import org.springframework.web.bind.annotation.*;
import java.util.List;
import java.util.Map;

@RestController
@RequestMapping("/api/products")
public class ProductController {
    private final ProductRepository repository;
    private final ProductEventOutboxService outbox;

    public ProductController(ProductRepository repository, ProductEventOutboxService outbox) {
        this.repository = repository;
        this.outbox = outbox;
    }

    @PostMapping
    @Transactional
    public ResponseEntity<Product> create(@Valid @RequestBody ProductRequest request) {
        Product product = new Product();
        apply(product, request);
        Product saved = repository.save(product);
        events.publishEvent(ProductEvent.from("CREATED", saved));
        return ResponseEntity.status(HttpStatus.CREATED).body(saved);
    }

    @GetMapping
    public List<Product> getAll(@RequestParam(required = false) String category) {
        return category != null && !category.isBlank()
            ? repository.findByCategoryIgnoreCaseAndActiveTrue(category)
            : repository.findByActiveTrue();
    }

    @GetMapping("/search")
    public List<Product> search(@RequestParam String q) {
        return repository.findByNameContainingIgnoreCaseAndActiveTrue(q);
    }

    @GetMapping("/{id}")
    public ResponseEntity<?> getOne(@PathVariable Long id) {
        return repository.findById(id)
            .<ResponseEntity<?>>map(ResponseEntity::ok)
            .orElseGet(() -> ResponseEntity.status(HttpStatus.NOT_FOUND).body(Map.of("error", "Product not found")));
    }

    @PutMapping("/{id}")
    @Transactional
    public ResponseEntity<?> update(@PathVariable Long id, @Valid @RequestBody ProductRequest request) {
        return repository.findById(id).<ResponseEntity<?>>map(product -> {
            apply(product, request);
            Product saved = repository.save(product);
            events.publishEvent(ProductEvent.from("UPDATED", saved));
            return ResponseEntity.ok(saved);
        }).orElseGet(() -> ResponseEntity.status(HttpStatus.NOT_FOUND).body(Map.of("error", "Product not found")));
    }

    @DeleteMapping("/{id}")
    @Transactional
    public ResponseEntity<?> delete(@PathVariable Long id) {
        return repository.findById(id).<ResponseEntity<?>>map(product -> {
            product.setActive(false);
            Product saved = repository.save(product);
            events.publishEvent(ProductEvent.from("DELETED", saved));
            return ResponseEntity.noContent().build();
        }).orElseGet(() -> ResponseEntity.status(HttpStatus.NOT_FOUND).body(Map.of("error", "Product not found")));
    }

    private void apply(Product product, ProductRequest request) {
        product.setName(request.name());
        product.setDescription(request.description());
        product.setPrice(request.price());
        product.setCategory(request.category());
        product.setStock(request.stock());
        product.setActive(true);
    }
}
