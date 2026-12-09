import { useEffect, useMemo, useState } from "react";
import {
  ArrowRight, ArrowUpRight, Check, ChevronDown, Heart, Menu, Minus,
  Plus, Search, ShieldCheck, ShoppingBag, Sparkles, Truck, UserRound,
  X, RotateCcw,
} from "lucide-react";
import "./App.css";

const categories = ["All", "Electronics", "Fashion", "Home"];

const fallbackImages = {
  Electronics: "photo-1505740420928-5e560c06d30e",
  Fashion: "photo-1542291026-7eec264c27ff",
  Home: "photo-1507473885765-e6ed057f782c",
};

const categoryEditorial = [
  { name: "Electronics", note: "Smart essentials", image: "photo-1498049794561-7780e7231661" },
  { name: "Fashion", note: "Everyday expression", image: "photo-1483985988355-763728e1935b" },
  { name: "Home", note: "Make room for better", image: "photo-1600210492486-724fe5c67fb0" },
];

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

function imageUrl(image, width = 900) {
  if (!image) return `https://images.unsplash.com/${fallbackImages.Home}?w=${width}&q=85`;
  return image.startsWith("https://") || image.startsWith("http://")
    ? image
    : `https://images.unsplash.com/${image}?auto=format&fit=crop&w=${width}&q=85`;
}

function money(value) {
  return new Intl.NumberFormat("en-IN", {
    style: "currency",
    currency: "INR",
    maximumFractionDigits: 0,
  }).format(value);
}

function App() {
  const [search, setSearch] = useState("");
  const [category, setCategory] = useState("All");
  const [sort, setSort] = useState("featured");
  const [cart, setCart] = useState([]);
  const [cartOpen, setCartOpen] = useState(false);
  const [loginOpen, setLoginOpen] = useState(false);
  const [selectedProduct, setSelectedProduct] = useState(null);
  const [wishlist, setWishlist] = useState([]);
  const [notice, setNotice] = useState("");
  const [authMode, setAuthMode] = useState("login");
  const [authLoading, setAuthLoading] = useState(false);
  const [authError, setAuthError] = useState("");
  const [authForm, setAuthForm] = useState({ fullName: "", email: "", password: "" });
  const [user, setUser] = useState(null);
  const [products, setProducts] = useState([]);
  const [productsLoading, setProductsLoading] = useState(true);
  const [productsError, setProductsError] = useState("");
  const [searchResults, setSearchResults] = useState(null);
  const [searchLoading, setSearchLoading] = useState(false);
  const [searchError, setSearchError] = useState("");
  const [searchRetry, setSearchRetry] = useState(0);
  const [mobileMenuOpen, setMobileMenuOpen] = useState(false);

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
          setProductsError("We couldn't load the collection. Please try again.");
        }
      })
      .finally(() => {
        if (!controller.signal.aborted) setProductsLoading(false);
      });
    return () => controller.abort();
  }, []);

  useEffect(() => {
    if (!search.trim() && category === "All") return undefined;

    const controller = new AbortController();
    const params = new URLSearchParams({ q: search.trim() });
    if (category !== "All") params.set("category", category);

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
    }, 280);

    return () => {
      window.clearTimeout(timer);
      controller.abort();
    };
  }, [search, category, searchRetry]);

  useEffect(() => {
    const token = sessionStorage.getItem("shopsphere_token");
    if (!token) return undefined;

    const controller = new AbortController();
    fetch("/api/users/me", {
      headers: { Authorization: `Bearer ${token}` },
      signal: controller.signal,
    })
      .then(async response => {
        if (!response.ok) throw new Error("Session expired");
        return response.json();
      })
      .then(profile => setUser(profile))
      .catch(error => {
        if (error.name !== "AbortError") {
          sessionStorage.removeItem("shopsphere_token");
          setUser(null);
        }
      });
    return () => controller.abort();
  }, []);

  function notify(message) {
    setNotice(message);
    window.setTimeout(() => setNotice(""), 2400);
  }

  async function handleAuthSubmit(event) {
    event.preventDefault();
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
          throw new Error(registerData.error || registerData.message || "Registration failed");
        }
      }

      const loginResponse = await fetch("/api/auth/login", {
        method: "POST",
        headers: { "Content-Type": "application/json" },
        body: JSON.stringify({ email: authForm.email, password: authForm.password }),
      });
      const loginData = await loginResponse.json().catch(() => ({}));
      if (!loginResponse.ok) {
        throw new Error(loginData.error || loginData.message || "Login failed");
      }

      sessionStorage.setItem("shopsphere_token", loginData.accessToken);
      const profileResponse = await fetch("/api/users/me", {
        headers: { Authorization: `Bearer ${loginData.accessToken}` },
      });
      const profile = await profileResponse.json().catch(() => ({}));
      if (!profileResponse.ok) throw new Error("Login succeeded, but profile retrieval failed");

      setUser(profile);
      setLoginOpen(false);
      setAuthForm({ fullName: "", email: "", password: "" });
      notify(`Welcome, ${profile.fullName || profile.email}!`);
    } catch (error) {
      setAuthError(error.message || "Something went wrong");
    } finally {
      setAuthLoading(false);
    }
  }

  function logout() {
    sessionStorage.removeItem("shopsphere_token");
    setUser(null);
    notify("You have been signed out");
  }

  const filtered = useMemo(() => {
    const source = searchResults === null ? products : searchResults;
    const sorted = [...source];
    if (sort === "price-low") sorted.sort((a, b) => a.price - b.price);
    if (sort === "price-high") sorted.sort((a, b) => b.price - a.price);
    if (sort === "name") sorted.sort((a, b) => a.name.localeCompare(b.name));
    return sorted;
  }, [products, searchResults, sort]);

  function handleSearchChange(value) {
    setSearch(value);
    setSearchError("");
    if (!value.trim() && category === "All") {
      setSearchResults(null);
      setSearchLoading(false);
    }
  }

  function selectCategory(nextCategory) {
    setCategory(nextCategory);
    setSearchError("");
    setMobileMenuOpen(false);
    if (nextCategory === "All" && !search.trim()) {
      setSearchResults(null);
      setSearchLoading(false);
    }
    document.getElementById("collection")?.scrollIntoView({ behavior: "smooth", block: "start" });
  }

  const cartCount = cart.reduce((sum, item) => sum + item.qty, 0);
  const cartTotal = cart.reduce((sum, item) => sum + item.price * item.qty, 0);

  function addToCart(product) {
    if (product.stock <= 0) return;
    setCart(current => {
      const found = current.find(item => item.id === product.id);
      if (found && found.qty >= product.stock) return current;
      return found
        ? current.map(item => item.id === product.id ? { ...item, qty: item.qty + 1 } : item)
        : [...current, { ...product, qty: 1 }];
    });
    notify(`${product.name} added to your bag`);
  }

  function changeQty(id, amount) {
    setCart(current => current
      .map(item => item.id === id
        ? { ...item, qty: Math.min(item.stock, item.qty + amount) }
        : item)
      .filter(item => item.qty > 0));
  }

  function toggleWishlist(id) {
    setWishlist(current => current.includes(id)
      ? current.filter(item => item !== id)
      : [...current, id]);
  }

  function scrollToCollection() {
    setCategory("All");
    setSearch("");
    setSearchResults(null);
    document.getElementById("collection")?.scrollIntoView({ behavior: "smooth" });
  }

  return (
    <div className="shop-app">
      <div className="announcement-bar">
        <span>Complimentary delivery on orders over ₹999</span>
        <span className="announcement-divider">/</span>
        <span>A considered way to shop</span>
      </div>

      <header className="site-header">
        <a className="brand" href="#" aria-label="ShopSphere home" onClick={() => window.scrollTo({ top: 0, behavior: "smooth" })}>
          <span className="brand-symbol">s.</span>
          <span className="brand-name">shopsphere</span>
        </a>

        <nav className={mobileMenuOpen ? "main-nav is-open" : "main-nav"} aria-label="Main navigation">
          <button className={category === "All" ? "nav-item current" : "nav-item"} onClick={() => selectCategory("All")}>Discover</button>
          {categories.filter(item => item !== "All").map(item => (
            <button key={item} className={category === item ? "nav-item current" : "nav-item"} onClick={() => selectCategory(item)}>{item}</button>
          ))}
        </nav>

        <div className="header-tools">
          <label className="header-search">
            <Search size={17} strokeWidth={1.7} />
            <input value={search} onChange={event => handleSearchChange(event.target.value)} placeholder="Search the edit" aria-label="Search products" />
            {search && <button type="button" onClick={() => handleSearchChange("")} aria-label="Clear search"><X size={15} /></button>}
          </label>
          <button className="icon-action account-action" onClick={() => user ? logout() : (setAuthMode("login"), setAuthError(""), setLoginOpen(true))} aria-label={user ? "Sign out" : "Account"}>
            <UserRound size={19} strokeWidth={1.6} />
            <span>{user ? "Sign out" : "Account"}</span>
          </button>
          <button className="icon-action bag-action" onClick={() => setCartOpen(true)} aria-label={`Shopping bag, ${cartCount} items`}>
            <ShoppingBag size={19} strokeWidth={1.6} />
            <span>Bag</span><b>{cartCount}</b>
          </button>
          <button className="mobile-menu-toggle" onClick={() => setMobileMenuOpen(value => !value)} aria-label="Toggle navigation">
            {mobileMenuOpen ? <X size={22} /> : <Menu size={22} />}
          </button>
        </div>
      </header>

      <main>
        <section className="hero-section">
          <div className="hero-copy">
            <div className="eyebrow"><span className="eyebrow-line" /> THE EVERYDAY EDITION · VOL. 01</div>
            <h1>Good things.<br /><em>Well chosen.</em></h1>
            <p>A thoughtful collection of things to use, wear and live with. Discover pieces that make the everyday feel a little more considered.</p>
            <button className="dark-button" onClick={scrollToCollection}>Explore the collection <ArrowUpRight size={16} /></button>
            <div className="hero-footnote"><span>01</span><span>Objects for a life in motion</span></div>
          </div>
          <div className="hero-visual">
            <img src="https://images.unsplash.com/photo-1441986300917-64674bd600d8?auto=format&fit=crop&w=1500&q=90" alt="Curated contemporary retail space" />
            <div className="hero-image-caption"><span>THE SHOPSPHERE JOURNAL</span><span>Discover your point of view <ArrowUpRight size={13} /></span></div>
            <div className="hero-index">01 — 03</div>
          </div>
        </section>

        <section className="promise-strip" aria-label="Shopping benefits">
          <div><Truck size={19} strokeWidth={1.5} /><span><strong>Thoughtful delivery</strong><small>Free over ₹999</small></span></div>
          <div><ShieldCheck size={19} strokeWidth={1.5} /><span><strong>Secure by design</strong><small>Your account, protected</small></span></div>
          <div><RotateCcw size={19} strokeWidth={1.5} /><span><strong>Easy to explore</strong><small>A simple shopping experience</small></span></div>
          <div><Sparkles size={19} strokeWidth={1.5} /><span><strong>Always discovering</strong><small>Fresh finds, all in one place</small></span></div>
        </section>

        <section className="category-section">
          <div className="section-kicker">A WORLD OF GOOD THINGS <span>02 / CATEGORIES</span></div>
          <div className="category-heading">
            <h2>Find your <em>kind of thing.</em></h2>
            <p>Different interests. One considered destination.</p>
          </div>
          <div className="category-grid">
            {categoryEditorial.map((item, index) => (
              <button className="category-tile" key={item.name} onClick={() => selectCategory(item.name)}>
                <img src={imageUrl(item.image, 900)} alt="" loading="lazy" />
                <span className="category-shade" />
                <span className="category-number">0{index + 1}</span>
                <span className="category-copy"><small>{item.note}</small><strong>{item.name}</strong></span>
                <span className="category-arrow"><ArrowUpRight size={18} /></span>
              </button>
            ))}
          </div>
        </section>

        <section className="collection-section" id="collection">
          <div className="section-kicker">THE SHOPSPHERE SELECTION <span>03 / THE COLLECTION</span></div>
          <div className="collection-heading">
            <div>
              <h2>{search ? "Search results" : category === "All" ? "The considered collection." : `The ${category.toLowerCase()} edit.`}</h2>
              <p>{search ? `Showing matches for “${search}”` : "Useful, beautiful, and ready for everyday life."}</p>
            </div>
            <div className="collection-controls">
              <span>{filtered.length} pieces</span>
              <label className="sort-control">Sort <ChevronDown size={14} />
                <select value={sort} onChange={event => setSort(event.target.value)} aria-label="Sort products">
                  <option value="featured">Featured</option>
                  <option value="price-low">Price: low to high</option>
                  <option value="price-high">Price: high to low</option>
                  <option value="name">Name</option>
                </select>
              </label>
            </div>
          </div>

          <div className="filter-row">
            {categories.map(item => (
              <button key={item} className={category === item ? "filter-chip active" : "filter-chip"} onClick={() => selectCategory(item)}>{item === "All" ? "Everything" : item}</button>
            ))}
          </div>

          {productsError && searchResults === null && (
            <div className="status-message error-message" role="alert">
              <p>{productsError}</p><button className="outline-button" onClick={() => window.location.reload()}>Try again</button>
            </div>
          )}
          {searchError && (
            <div className="status-message error-message" role="alert">
              <p>{searchError}</p><button className="outline-button" onClick={() => setSearchRetry(value => value + 1)}>Retry search</button>
            </div>
          )}
          {productsLoading && searchResults === null ? (
            <div className="status-message" role="status">Gathering the collection…</div>
          ) : searchLoading ? (
            <div className="status-message" role="status">Finding your good things…</div>
          ) : !productsError && !searchError && (
            <div className="product-grid">
              {filtered.map((product, index) => (
                <article className="product-card" key={product.id}>
                  <div className="product-image-wrap">
                    <button className="product-image-button" onClick={() => setSelectedProduct(product)} aria-label={`View ${product.name}`}>
                      <img src={imageUrl(product.image, 850)} alt={product.name} loading="lazy" decoding="async" />
                    </button>
                    {product.tag && <span className="product-label">{product.tag}</span>}
                    <button className={wishlist.includes(product.id) ? "wishlist-button saved" : "wishlist-button"} onClick={() => toggleWishlist(product.id)} aria-label={wishlist.includes(product.id) ? "Remove from wishlist" : "Add to wishlist"}>
                      <Heart size={17} fill={wishlist.includes(product.id) ? "currentColor" : "none"} strokeWidth={1.6} />
                    </button>
                    <button className="quick-view-button" onClick={() => setSelectedProduct(product)}>Quick view <ArrowUpRight size={14} /></button>
                  </div>
                  <div className="product-meta"><span>{product.category}</span><span>№ {String(index + 1).padStart(2, "0")}</span></div>
                  <button className="product-name-button" onClick={() => setSelectedProduct(product)}>{product.name}</button>
                  {product.description && <p className="product-description">{product.description}</p>}
                  <div className="product-purchase-row">
                    <div><strong>{money(product.price)}</strong><small>{product.stock > 0 ? "In the collection" : "Currently unavailable"}</small></div>
                    <button className="add-button" disabled={product.stock <= 0 || cart.some(item => item.id === product.id && item.qty >= product.stock)} onClick={() => addToCart(product)} aria-label={`Add ${product.name} to bag`}>
                      <Plus size={16} /> Add
                    </button>
                  </div>
                </article>
              ))}
            </div>
          )}
          {!productsLoading && !searchLoading && !productsError && !searchError && filtered.length === 0 && (
            <div className="empty-state"><Search size={25} /><h3>Nothing found just yet.</h3><p>Try another search or explore a different category.</p><button className="outline-button" onClick={() => { setSearch(""); selectCategory("All"); }}>View everything</button></div>
          )}
        </section>

        <section className="closing-note">
          <div className="closing-mark">s.</div>
          <div><span className="eyebrow">A NOTE FROM SHOPSPHERE</span><h2>Less noise.<br /><em>More good things.</em></h2></div>
          <p>We believe shopping should feel simple: discover something useful, find something you love, and make it part of your everyday.</p>
          <button onClick={scrollToCollection}>Back to the collection <ArrowRight size={16} /></button>
        </section>
      </main>

      <footer className="site-footer">
        <a className="brand" href="#" onClick={() => window.scrollTo({ top: 0, behavior: "smooth" })}><span className="brand-symbol">s.</span><span className="brand-name">shopsphere</span></a>
        <span>Objects for a life in motion.</span>
        <span>© 2026 ShopSphere</span>
      </footer>

      {notice && <div className="toast-message" role="status"><Check size={16} /> {notice}</div>}

      {cartOpen && (
        <div className="modal-backdrop" onClick={() => setCartOpen(false)}>
          <aside className="cart-drawer" onClick={event => event.stopPropagation()} aria-label="Shopping bag">
            <div className="drawer-header"><div><span className="eyebrow">YOUR SELECTION</span><h2>Your bag <small>({cartCount})</small></h2></div><button className="close-button" onClick={() => setCartOpen(false)} aria-label="Close bag"><X /></button></div>
            {cart.length === 0 ? (
              <div className="empty-bag"><ShoppingBag size={34} strokeWidth={1.3} /><h3>A little room for something good.</h3><p>Your bag is currently empty.</p><button className="dark-button" onClick={() => setCartOpen(false)}>Continue exploring <ArrowRight size={15} /></button></div>
            ) : (
              <>
                <div className="cart-lines">{cart.map(item => (
                  <div className="cart-line" key={item.id}>
                    <img src={imageUrl(item.image, 260)} alt={item.name} />
                    <div className="cart-line-copy"><span>{item.category}</span><strong>{item.name}</strong><b>{money(item.price)}</b><div className="quantity-control"><button onClick={() => changeQty(item.id, -1)} aria-label={`Decrease ${item.name} quantity`}><Minus size={13} /></button><span>{item.qty}</span><button onClick={() => changeQty(item.id, 1)} disabled={item.qty >= item.stock} aria-label={`Increase ${item.name} quantity`}><Plus size={13} /></button></div></div>
                  </div>
                ))}</div>
                <div className="drawer-total"><div><span>Subtotal</span><strong>{money(cartTotal)}</strong></div><p>This demo bag is held in the current page session. Order placement and payment are not connected yet.</p><button className="dark-button full-button" onClick={() => notify("Checkout is not connected yet. No order or payment was created.")}>Checkout coming soon <ArrowRight size={15} /></button></div>
              </>
            )}
          </aside>
        </div>
      )}

      {loginOpen && (
        <div className="modal-backdrop centered-backdrop" onClick={() => setLoginOpen(false)}>
          <div className="auth-modal" onClick={event => event.stopPropagation()}>
            <button className="close-button auth-close" onClick={() => setLoginOpen(false)} aria-label="Close account dialog"><X /></button>
            <span className="brand-symbol auth-symbol">s.</span>
            <span className="eyebrow">YOUR SHOPSPHERE ACCOUNT</span>
            <h2>{authMode === "login" ? "Welcome back." : "A good place to start."}</h2>
            <p>{authMode === "login" ? "Sign in to pick up where you left off." : "Create an account and make yourself at home."}</p>
            <form onSubmit={handleAuthSubmit}>
              {authMode === "register" && <label>Full name<input type="text" required minLength="2" maxLength="100" placeholder="Your full name" value={authForm.fullName} onChange={event => setAuthForm({ ...authForm, fullName: event.target.value })} /></label>}
              <label>Email address<input type="email" required maxLength="255" placeholder="you@example.com" value={authForm.email} onChange={event => setAuthForm({ ...authForm, email: event.target.value })} /></label>
              <label>Password<input type="password" required minLength="8" maxLength="72" placeholder="At least 8 characters" value={authForm.password} onChange={event => setAuthForm({ ...authForm, password: event.target.value })} /></label>
              {authError && <p className="auth-error" role="alert">{authError}</p>}
              <button className="dark-button full-button" type="submit" disabled={authLoading}>{authLoading ? "Please wait…" : authMode === "login" ? "Sign in" : "Create account"} <ArrowRight size={15} /></button>
            </form>
            <div className="auth-switch">{authMode === "login" ? "New around here?" : "Already have an account?"}<button onClick={() => { setAuthMode(authMode === "login" ? "register" : "login"); setAuthError(""); }}>{authMode === "login" ? "Create an account" : "Sign in"}</button></div>
          </div>
        </div>
      )}

      {selectedProduct && (
        <div className="modal-backdrop centered-backdrop" onClick={() => setSelectedProduct(null)}>
          <div className="quick-view-modal" onClick={event => event.stopPropagation()}>
            <button className="close-button quick-close" onClick={() => setSelectedProduct(null)} aria-label="Close product details"><X /></button>
            <div className="quick-view-image"><img src={imageUrl(selectedProduct.image, 1000)} alt={selectedProduct.name} /></div>
            <div className="quick-view-copy"><span className="eyebrow">{selectedProduct.category} · SHOPSPHERE SELECTION</span><h2>{selectedProduct.name}</h2><strong className="quick-price">{money(selectedProduct.price)}</strong><p>{selectedProduct.description || "A considered addition to your everyday collection."}</p><span className="quick-stock">{selectedProduct.stock > 0 ? `${selectedProduct.stock} available` : "Currently unavailable"}</span><button className="dark-button full-button" disabled={selectedProduct.stock <= 0 || cart.some(item => item.id === selectedProduct.id && item.qty >= selectedProduct.stock)} onClick={() => { addToCart(selectedProduct); setSelectedProduct(null); }}>Add to bag <ArrowRight size={15} /></button></div>
          </div>
        </div>
      )}
    </div>
  );
}

export default App;
