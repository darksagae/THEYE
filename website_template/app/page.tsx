import config from "../site.config.json";

export default function Home() {
  const wa = `https://wa.me/${config.whatsapp}`;
  return (
    <div className="wrap">
      <nav>
        {/* Drop the client's logo at public/logo.png (transparent PNG). */}
        {/* eslint-disable-next-line @next/next/no-img-element */}
        <img src="/logo.png" alt={`${config.companyName} logo`} />
        <span className="name">{config.companyName}</span>
        <span className="spacer" />
        <a className="cta" href={wa} target="_blank" rel="noreferrer">
          WhatsApp us
        </a>
      </nav>

      <header className="hero">
        <h1>{config.companyName}</h1>
        <p className="tagline">{config.tagline}</p>
        <p className="about">{config.about}</p>
        <a className="cta" href={`tel:${config.phone.replace(/\s/g, "")}`}>
          Call {config.phone}
        </a>
      </header>

      <section className="cards">
        {config.services.map((s) => (
          <div className="card" key={s.title}>
            <h3>{s.title}</h3>
            <p>{s.text}</p>
          </div>
        ))}
      </section>

      <section className="contact">
        <div>
          <span>Phone</span>
          <strong>{config.phone}</strong>
        </div>
        <div>
          <span>E-mail</span>
          <strong>{config.email}</strong>
        </div>
        <div>
          <span>Address</span>
          <strong>{config.address}</strong>
        </div>
        <div>
          <span>Working hours</span>
          <strong>{config.hours}</strong>
        </div>
        {config.socials.facebook && (
          <div>
            <span>Facebook</span>
            <strong>{config.socials.facebook}</strong>
          </div>
        )}
        {config.socials.instagram && (
          <div>
            <span>Instagram</span>
            <strong>{config.socials.instagram}</strong>
          </div>
        )}
        {config.socials.tiktok && (
          <div>
            <span>TikTok</span>
            <strong>{config.socials.tiktok}</strong>
          </div>
        )}
      </section>

      <footer>
        © {new Date().getFullYear()} {config.companyName} · Website by{" "}
        7VoidLabs
      </footer>
    </div>
  );
}
