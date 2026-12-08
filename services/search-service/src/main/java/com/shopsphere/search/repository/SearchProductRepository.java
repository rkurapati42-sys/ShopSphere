package com.shopsphere.search.repository;

import com.shopsphere.search.model.SearchProduct;
import org.springframework.data.jpa.repository.JpaRepository;
import java.util.List;

public interface SearchProductRepository extends JpaRepository<SearchProduct, Long> {
    List<SearchProduct> findByActiveTrueAndNameContainingIgnoreCase(String q);
    List<SearchProduct> findByActiveTrueAndCategoryIgnoreCase(String category);
    List<SearchProduct> findByActiveTrueAndNameContainingIgnoreCaseAndCategoryIgnoreCase(String q, String category);
    List<SearchProduct> findByActiveTrue();
}