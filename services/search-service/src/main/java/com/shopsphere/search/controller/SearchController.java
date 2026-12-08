package com.shopsphere.search.controller;

import com.shopsphere.search.model.SearchProduct;
import com.shopsphere.search.repository.SearchProductRepository;
import org.springframework.web.bind.annotation.*;
import java.util.List;

@RestController
@RequestMapping("/api/search/products")
public class SearchController {
    private final SearchProductRepository repository;
    public SearchController(SearchProductRepository repository){this.repository=repository;}

    @GetMapping
    public List<SearchProduct> search(@RequestParam(defaultValue="") String q,
                                      @RequestParam(required=false) String category){
        boolean hasQ=q!=null && !q.isBlank();
        boolean hasCategory=category!=null && !category.isBlank();
        if(hasQ && hasCategory) return repository.findByActiveTrueAndNameContainingIgnoreCaseAndCategoryIgnoreCase(q,category);
        if(hasQ) return repository.findByActiveTrueAndNameContainingIgnoreCase(q);
        if(hasCategory) return repository.findByActiveTrueAndCategoryIgnoreCase(category);
        return repository.findByActiveTrue();
    }
}