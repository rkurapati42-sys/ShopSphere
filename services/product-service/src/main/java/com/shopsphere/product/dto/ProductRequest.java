package com.shopsphere.product.dto;

import jakarta.validation.constraints.*;
import java.math.BigDecimal;

public record ProductRequest(
    @NotBlank @Size(max = 150) String name,
    @Size(max = 2000) String description,
    @NotNull @DecimalMin("0.01") BigDecimal price,
    @NotBlank @Size(max = 80) String category,
    @NotNull @Min(0) Integer stock
) {}
