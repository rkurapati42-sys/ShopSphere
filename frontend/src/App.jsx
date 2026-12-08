import { useEffect, useMemo, useState } from "react";
import "./App.css";

const categories = ["All", "Electronics", "Fashion", "Home"];

const fallbackImages = {
  Electronics: "photo-1505740420928-5e560c06d30e",
  Fashion: "photo-1542291026-7eec264c27ff",
  Home: "photo-1507473885765-e6ed057f782c",
};

function toCardProduct(product) {
  return {
    ...product,
    id: product.id ?? product.productId,
    name: product.name ?? "Unnamed product",
    description: product.description ?? "",
    category: product.category ?? "Other",
    price: Number(product.price ?? 0),
    stock: Number(product.stock ?? 0),
    image: product.imageUrl ?? product.image ?? fallbackImages[product.category] ?? fallbackImages.Home,
    tag: product.tag ?? "",
  };
}

function getProductImageUrl(image) {
  return image.startsWith("https://") || image.startsWith("http://")
    ? image
    : `https://images.unsplash.com/${image}?w=650&q=80`;
}

function App() {
  const [search, setSearch] = useState("");
  const [category, setCategory] = useState("All");
  const [cart, setCart] = useState([]);
  const [cartOpen, setCartOpen] = useState(false);
  const [loginOpen, setLoginOpen] = useState(false);
  const [notice, setNotice] = useState("");
  const [authMode, setAuthMode] = useState("login");
  const [authLoading, setAuthLoading] = useState(false);
  const [authError, setAuthError] = useState("");
  const [authForm, setAuthForm] = useState({
    fullName: "",
    email: "",
    password: "",
  });
  const [user, setUser] = useState(null);
  const [products, setProducts] = useState([]);
  const [productsLoading, setProductsLoading] = useState(true);
  const [productsError, setProductsError] = useState("");
  const [searchResults, setSearchResults] = useState(null);
  const [searchLoading, setSearchLoading] = useState(false);
  const [searchError, setSearchError] = useState("");
  const [searchRetry, setSearchRetry] = useState(0);

  useEffect(() => {
    const controller = new AbortController();
    fetch("/api/products", { signal: controller.signal })
      .then(async response => {
        if (!response.ok) throw new Error("Product catalogue request failed");
        return response.json();
      })
      .then(data => {
        if (!Array.isArray(data)) throw new Error("Unexpected product catalogue response");
        setProducts(data.map(toCardProduct));
        setProductsError("");
      })
      .catch(error => {
        if (error.name !== "AbortError") {
          console.error("Could not load product catalogue", error);
          setProductsError("We couldn't load the catalogue. Please try again.");
        }
      })
      .finally(() => {
        if (!controller.signal.aborted) setProductsLoading(false);
      });
    return () => controller.abort();
  }, []);

  useEffect(() => {
    if (!search.trim() && category === "All") return;
    const controller = new AbortController();
    const params = new URLSearchParams({ q: search.trim() });
    if (category !== "All") params.set("category", category);

    // Debounce keystrokes so each character does not trigger a backend request.
    const timer = window.setTimeout(() => {
      setSearchLoading(true);
      setSearchError("");
      fetch(`/api/search/products?${params.toString()}`, { signal: controller.signal })
        .then(async response => {
          if (!response.ok) throw new Error(`Search service returned HTTP ${response.status}`);
          const data = await response.json();
          if (!Array.isArray(data)) throw new Error("Unexpected search response");
          return data;
        })
        .then(data => setSearchResults(data.map(toCardProduct)))
        .catch(error => {
          if (error.name !== "AbortError") {
            console.error("Product search failed", error);
            setSearchResults([]);
            setSearchError("Search is temporarily unavailable. Please try again.");
          }
        })
        .finally(() => {
          if (!controller.signal.aborted) setSearchLoading(false);
        });
    }, 300);

    return () => {
      window.clearTimeout(timer);
      controller.abort();
    };
  }, [search, category, searchRetry]);

  useEffect(() => {
    const token = sessionStorage.getItem("shopsphere_token");
    if (!token) return;

    fetch("/api/users/me", {
      headers: { Authorization: `Bearer ${token}` },
    })
      .then(async response => {
        if (!response.ok) throw new Error("Session expired");
        return response.json();
      })
      .then(profile => setUser(profile))
      .catch(() => {
        sessionStorage.removeItem("shopsphere_token");
        setUser(null);
      });
  }, []);

  async function handleAuthSubmit(e) {
    e.preventDefault();
    setAuthLoading(true);
    setAuthError("");

    try {
      if (authMode === "register") {
        const registerResponse = await fetch("/api/auth/register", {
          method: "POST",
          headers: { "Content-Type": "application/json" },
          body: JSON.stringify(authForm),
        });

        const registerData = await registerResponse.json().catch(() => ({}));

        if (!registerResponse.ok) {
          throw new Error(
            registerData.error || registerData.message || "Registration failed"
          );
        }
      }

      const loginResponse = await fetch("/api/auth/login", {
        method: "POST",
        headers: { "Content-Type": "application/json" },
        body: JSON.stringify({
          email: authForm.email,
          password: authForm.password,
        }),
      });

      const loginData = await loginResponse.json().catch(() => ({}));

      if (!loginResponse.ok) {
        throw new Error(
          loginData.error || loginData.message || "Login failed"
        );
      }

      sessionStorage.setItem("shopsphere_token", loginData.accessToken);

      const profileResponse = await fetch("/api/users/me", {
        headers: {
          Authorization: `Bearer ${loginData.accessToken}`,
        },
      });

      const profile = await profileResponse.json().catch(() => ({}));

      if (!profileResponse.ok) {
        throw new Error("Login succeeded, but profile retrieval failed");
      }

      setUser(profile);
      setLoginOpen(false);
      setAuthForm({ fullName: "", email: "", password: "" });
      setNotice(`Welcome, ${profile.fullName || profile.email}!`);
    } catch (error) {
      setAuthError(error.message || "Something went wrong");
    } finally {
      setAuthLoading(false);
    }
  }

  function logout() {
    sessionStorage.removeItem("shopsphere_token");
    setUser(null);
    setNotice("You have been signed out");
  }

  const filtered = useMemo(
    () => searchResults === null ? products : searchResults,
    [products, searchResults]
  );

  function handleSearchChange(value) {
    setSearch(value);
    setSearchError("");
    if (!value.trim() && category === "All") {
      setSearchResults(null);
      setSearchError("");
      setSearchLoading(false);
    }
  }

  function selectCategory(nextCategory) {
    setCategory(nextCategory);
    setSearchError("");
    if (nextCategory === "All" && !search.trim()) {
      setSearchResults(null);
      setSearchError("");
      setSearchLoading(false);
    }
  }

  const count = cart.reduce((sum, item) => sum + item.qty, 0);
  const total = cart.reduce((sum, item) => sum + item.price * item.qty, 0);

  function addToCart(product) {
    setCart(current => {
      const found = current.find(item => item.id === product.id);
      return found
        ? current.map(item => item.id === product.id ? { ...item, qty: item.qty + 1 } : item)
        : [...current, { ...product, qty: 1 }];
    });
    setNotice(`${product.name} added to cart`);
    setTimeout(() => setNotice(""), 2200);
  }

  function changeQty(id, amount) {
    setCart(current => current
      .map(item => item.id === id
        ? { ...item, qty: Math.min(item.stock, item.qty + amount) }
        : item)
      .filter(item => item.qty > 0));
  }

  return (
    <div className="app">
      <div className="announcement">FREE DELIVERY ON ORDERS ABOVE ₹999 &nbsp; · &nbsp; SHOP THE LATEST COLLECTION</div>

      <header className="header">
        <a className="logo" href="#"><span className="logo-mark">S</span> ShopSphere<span className="logo-dot">.</span></a>
        <div className="search">
          <span>⌕</span>
          <input value={search} onChange={e => handleSearchChange(e.target.value)} placeholder="Search products, brands and more..." />
          <button onClick={() => selectCategory("All")}>Search</button>
        </div>
        <div className="header-actions">
          <button
            className="text-button"
            onClick={() => user ? logout() : (setAuthMode("login"), setAuthError(""), setLoginOpen(true))}
          >
            ♙ <span>{user ? `${user.fullName || user.email} · Logout` : "Account"}</span>
          </button>
          <button className="cart-button" onClick={() => setCartOpen(true)}>🛍 <span>Cart</span><b>{count}</b></button>
        </div>
      </header>

      <nav className="nav">
        <div className="nav-inner">
          <span className="nav-label">EXPLORE</span>
          {categories.map(c => <button key={c} className={category === c ? "nav-link active" : "nav-link"} onClick={() => setCategory(c)}>{c === "All" ? "All Products" : c}</button>)}
          <span className="nav-spacer" />
          <span className="nav-promo">✨ Discover something new</span>
        </div>
      </nav>

      <main>
        <section className="hero">
          <div className="hero-content">
            <span className="eyebrow">THE NEW SEASON IS HERE</span>
            <h1>Find your next<br /><em>favourite thing.</em></h1>
            <p>Thoughtfully picked products. Everyday essentials.<br />A better way to shop, all in one place.</p>
            <button className="primary-button" onClick={() => { setCategory("All"); document.getElementById("products").scrollIntoView({ behavior: "smooth" }); }}>Explore collection <span>→</span></button>
            <div className="hero-trust"><span>✓</span> Secure checkout <span>✓</span> Quality picks <span>✓</span> Easy shopping</div>
          </div>
          <div className="hero-image">
            <img src="https://images.unsplash.com/photo-1441986300917-64674bd600d8?w=1000&q=85" alt="Modern shopping collection" />
            <div className="hero-card"><strong>Curated for you</strong><span>Everyday finds, elevated.</span></div>
          </div>
        </section>

        <section className="benefits">
          <div><span>🚚</span><section><b>Free delivery</b><small>On orders above ₹999</small></section></div>
          <div><span>🔒</span><section><b>Secure payments</b><small>Your data stays protected</small></section></div>
          <div><span>↩</span><section><b>Easy returns</b><small>Simple return experience</small></section></div>
          <div><span>♡</span><section><b>Made for you</b><small>Products worth discovering</small></section></div>
        </section>

        <section className="products-section" id="products">
          <div className="section-heading">
            <div><span className="eyebrow">THE SHOPSPHERE EDIT</span><h2>{category === "All" ? "Discover our collection" : category}</h2><p>Good finds. Great prices. Just for you.</p></div>
            <span className="result-count">{filtered.length} products</span>
          </div>
          <div className="category-pills">
            {categories.map(c => <button key={c} onClick={() => selectCategory(c)} className={category === c ? "pill selected" : "pill"}>{c}</button>)}
          </div>
          {productsError && searchResults === null && (
            <div className="status-panel error-panel" role="alert">
              <p>{productsError}</p>
              <button className="secondary-button" onClick={() => window.location.reload()}>Retry</button>
            </div>
          )}
          {searchError && (
            <div className="status-panel error-panel" role="alert">
              <p>{searchError}</p>
              <button className="secondary-button" onClick={() => setSearchRetry(value => value + 1)}>Retry search</button>
            </div>
          )}
          {productsLoading && searchResults === null ? (
            <div className="status-panel" role="status">Loading the ShopSphere collection…</div>
          ) : searchLoading ? (
            <div className="status-panel" role="status">Searching products…</div>
          ) : !productsError && !searchError && (
          <div className="product-grid">
            {filtered.map(p => (
              <article className="product-card" key={p.id}>
                <div className="product-image">
                  <img src={getProductImageUrl(p.image)} alt={p.name} loading="lazy" decoding="async" />
                  {p.tag && <span className="product-tag">{p.tag}</span>}
                  <button className="heart" title="Save product" onClick={() => setNotice("Wishlist feature coming soon")}>♡</button>
                </div>
                <div className="product-info">
                  <span className="product-category">{p.category}</span>
                  <h3>{p.name}</h3>
                  {p.description && <p className="product-description">{p.description}</p>}
                  <div className="product-stock">{p.stock > 0 ? `${p.stock} available` : "Out of stock"}</div>
                  <div className="product-bottom">
                    <div><strong>₹{p.price.toLocaleString("en-IN")}</strong></div>
                    <button className="add-button" disabled={p.stock <= 0} onClick={() => addToCart(p)}>+ Add</button>
                    <button className="add-button" disabled={p.stock <= 0 || cart.some(item => item.id === p.id && item.qty >= p.stock)} onClick={() => addToCart(p)}>+ Add</button>
                  </div>
                </div>
              </article>
            ))}
          </div>
          )}
          {!productsLoading && !searchLoading && !productsError && !searchError && filtered.length === 0 && (
            <div className="empty" role="status">No products found. Try another search or category.</div>
          )}
        </section>

        <section className="newsletter">
          <div><span className="eyebrow">STAY IN THE LOOP</span><h2>A little something<br />good in your inbox.</h2><p>New arrivals, special finds and updates from ShopSphere.</p></div>
          <form onSubmit={e => { e.preventDefault(); setNotice("Newsletter signup is not connected yet."); }}>
            <input type="email" required placeholder="Enter your email address" aria-label="Email address" />
            <button className="primary-button" type="submit">Notify me →</button>
          </form>
        </section>
      </main>

      <footer><a className="logo" href="#"><span className="logo-mark">S</span> ShopSphere<span className="logo-dot">.</span></a><span>Discover more. Shop better.</span><span>© 2026 ShopSphere</span></footer>

      {notice && <div className="toast">✓ &nbsp;{notice}</div>}

      {cartOpen && <div className="overlay" onClick={() => setCartOpen(false)}>
        <aside className="drawer" onClick={e => e.stopPropagation()}>
          <div className="drawer-heading"><h2>Your cart ({count})</h2><button onClick={() => setCartOpen(false)}>✕</button></div>
          {cart.length === 0 ? <div className="empty-cart"><span>🛍</span><h3>Your cart is waiting</h3><p>Discover something you love.</p><button className="primary-button" onClick={() => setCartOpen(false)}>Continue shopping</button></div> :
            <><div className="cart-items">{cart.map(item => <div className="cart-item" key={item.id}>
              <img src={getProductImageUrl(item.image)} alt={item.name} loading="lazy" decoding="async" />
              <div className="cart-item-info"><b>{item.name}</b><strong>₹{item.price.toLocaleString("en-IN")}</strong><div className="quantity"><button onClick={() => changeQty(item.id, -1)}>−</button><span>{item.qty}</span><button onClick={() => changeQty(item.id, 1)}>+</button></div></div>
              <div className="cart-item-info"><b>{item.name}</b><strong>₹{item.price.toLocaleString("en-IN")}</strong><div className="quantity"><button onClick={() => changeQty(item.id, -1)}>−</button><span>{item.qty}</span><button aria-label={`Increase quantity of ${item.name}`} disabled={item.qty >= item.stock} onClick={() => changeQty(item.id, 1)}>+</button></div></div>
            </div>)}</div><div className="cart-footer"><div><span>Subtotal</span><strong>₹{total.toLocaleString("en-IN")}</strong></div><small>This demo cart is held only in this page session. Order placement and payment are not connected yet.</small><button className="primary-button" onClick={() => setNotice("Checkout is unavailable. No order or payment was created.")}>Checkout unavailable</button></div></>}
        </aside>
      </div>}

      {loginOpen && <div className="overlay" onClick={() => setLoginOpen(false)}>
        <div className="login-modal" onClick={e => e.stopPropagation()}>
          <button className="modal-close" onClick={() => setLoginOpen(false)}>✕</button>
          <span className="logo-mark">S</span>
          <h2>{authMode === "login" ? "Welcome back" : "Create your account"}</h2>
          <p>{authMode === "login" ? "Sign in to continue shopping." : "Join ShopSphere and discover something new."}</p>

          <form onSubmit={handleAuthSubmit}>
            {authMode === "register" && <>
              <label>Full name</label>
              <input
                type="text"
                required
                minLength="2"
                maxLength="100"
                placeholder="Your full name"
                value={authForm.fullName}
                onChange={e => setAuthForm({ ...authForm, fullName: e.target.value })}
              />
            </>}

            <label>Email address</label>
            <input
              type="email"
              required
              maxLength="255"
              placeholder="you@example.com"
              value={authForm.email}
              onChange={e => setAuthForm({ ...authForm, email: e.target.value })}
            />

            <label>Password</label>
            <input
              type="password"
              required
              minLength="8"
              maxLength="72"
              placeholder="At least 8 characters"
              value={authForm.password}
              onChange={e => setAuthForm({ ...authForm, password: e.target.value })}
            />

            {authError && <p role="alert" style={{ color: "#c0392b" }}>{authError}</p>}

            <button className="primary-button" type="submit" disabled={authLoading}>
              {authLoading
                ? "Please wait..."
                : authMode === "login" ? "Sign in →" : "Create account →"}
            </button>
          </form>

          <small>
            {authMode === "login" ? "New to ShopSphere? " : "Already have an account? "}
            <button
              type="button"
              className="text-button"
              onClick={() => {
                setAuthMode(authMode === "login" ? "register" : "login");
                setAuthError("");
              }}
            >
              {authMode === "login" ? "Create account" : "Sign in"}
            </button>
          </small>
        </div>
      </div>}
    </div>
  );
}

export default App;
