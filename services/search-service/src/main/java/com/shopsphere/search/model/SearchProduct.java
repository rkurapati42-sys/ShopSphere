package com.shopsphere.search.model;

import jakarta.persistence.*;
import java.math.BigDecimal;
import java.time.Instant;

@Entity
@Table(name = "search_products")
public class SearchProduct {
    @Id
    private Long productId;
    @Column(nullable=false, length=150) private String name;
    @Column(length=2000) private String description;
    @Column(nullable=false, precision=12, scale=2) private BigDecimal price;
    @Column(nullable=false, length=80) private String category;
    @Column(nullable=false) private Integer stock;
    @Column(nullable=false) private boolean active;
    @Column(nullable=false) private Instant sourceUpdatedAt;

    protected SearchProduct() {}
    public SearchProduct(Long id, String name, String description, BigDecimal price,
                         String category, Integer stock, boolean active, Instant updatedAt) {
        this.productId=id; this.name=name; this.description=description; this.price=price;
        this.category=category; this.stock=stock; this.active=active; this.sourceUpdatedAt=updatedAt;
    }
    public Long getProductId(){return productId;}
    public String getName(){return name;}
    public String getDescription(){return description;}
    public BigDecimal getPrice(){return price;}
    public String getCategory(){return category;}
    public Integer getStock(){return stock;}
    public boolean isActive(){return active;}
    public Instant getSourceUpdatedAt(){return sourceUpdatedAt;}
}