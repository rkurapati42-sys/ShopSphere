package com.shopsphere.account.controller;

import com.shopsphere.account.repository.AccountRepository;
import org.springframework.http.ResponseEntity;
import org.springframework.web.bind.annotation.*;
import java.util.Map;

@RestController
@RequestMapping("/api/users")
public class ProfileController {
    private final AccountRepository repository;

    public ProfileController(AccountRepository repository) {
        this.repository = repository;
    }

    @GetMapping("/me")
    public ResponseEntity<?> profile(
        org.springframework.security.core.Authentication authentication
    ) {
        return repository.findByEmail(authentication.getName())
            .<ResponseEntity<?>>map(account -> ResponseEntity.ok(Map.of(
                "id", account.getId(),
                "fullName", account.getFullName(),
                "email", account.getEmail(),
                "createdAt", account.getCreatedAt().toString()
            )))
            .orElseGet(() -> ResponseEntity.notFound().build());
    }
}
