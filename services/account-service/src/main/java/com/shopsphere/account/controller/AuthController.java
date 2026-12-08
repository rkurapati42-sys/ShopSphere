package com.shopsphere.account.controller;

import com.shopsphere.account.dto.LoginRequest;
import com.shopsphere.account.dto.RegisterRequest;
import com.shopsphere.account.entity.Account;
import com.shopsphere.account.repository.AccountRepository;
import com.shopsphere.account.security.JwtService;
import jakarta.validation.Valid;
import org.springframework.http.HttpStatus;
import org.springframework.http.ResponseEntity;
import org.springframework.security.crypto.password.PasswordEncoder;
import org.springframework.web.bind.annotation.*;

import java.util.Map;

@RestController
@RequestMapping("/api/auth")
public class AuthController {
    private final AccountRepository repository;
    private final PasswordEncoder passwordEncoder;
    private final JwtService jwtService;

    public AuthController(
        AccountRepository repository,
        PasswordEncoder passwordEncoder,
        JwtService jwtService
    ) {
        this.repository = repository;
        this.passwordEncoder = passwordEncoder;
        this.jwtService = jwtService;
    }

    @PostMapping("/register")
    public ResponseEntity<?> register(@Valid @RequestBody RegisterRequest request) {
        if (repository.existsByEmail(request.email().toLowerCase())) {
            return ResponseEntity.status(HttpStatus.CONFLICT)
                .body(Map.of("error", "Email is already registered"));
        }

        Account account = new Account();
        account.setFullName(request.fullName());
        account.setEmail(request.email().toLowerCase());
        account.setPassword(passwordEncoder.encode(request.password()));

        Account saved = repository.save(account);

        return ResponseEntity.status(HttpStatus.CREATED).body(Map.of(
            "id", saved.getId(),
            "fullName", saved.getFullName(),
            "email", saved.getEmail()
        ));
    }

    @PostMapping("/login")
    public ResponseEntity<?> login(@Valid @RequestBody LoginRequest request) {
        var account = repository.findByEmail(request.email().toLowerCase());

        if (account.isEmpty() ||
            !passwordEncoder.matches(request.password(), account.get().getPassword())) {
            return ResponseEntity.status(HttpStatus.UNAUTHORIZED)
                .body(Map.of("error", "Invalid email or password"));
        }

        return ResponseEntity.ok(Map.of(
            "accessToken", jwtService.generateToken(account.get().getEmail()),
            "tokenType", "Bearer",
            "expiresIn", 3600
        ));
    }
}
