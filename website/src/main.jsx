import React, { useEffect, useRef, useState } from 'react';
import { createRoot } from 'react-dom/client';
import { Alert, Button, Checkbox, Collapse, ConfigProvider, Form, Input, Segmented, Tabs } from 'antd';
import translations from './copy.json';
import './site.css';

const language = document.documentElement.lang;
const copy = translations[language];
const home = language === 'uz' ? '/uz/' : '/';
const navSections = ['features', 'setup', 'pricing', 'faq'];
const apiOrigin = (import.meta.env.VITE_API_ORIGIN || '').replace(/\/+$/, '');

function Brand({ href = home }) {
  return <a className="brand" href={href}><i className="mark" aria-hidden="true" />Simpl<span>POS</span></a>;
}

function DemoLink({ small = false }) {
  return <Button type="primary" size={small ? 'middle' : 'large'} className={small ? 'desktop-cta' : undefined} href="#demo">
    {copy.demo} <span aria-hidden="true">↗</span>
  </Button>;
}

function Eyebrow({ children }) {
  return <p className="eyebrow"><span />{children}</p>;
}

function Checks({ items }) {
  return <ul className="checks">{items.map(item => <li key={item}>{item}</li>)}</ul>;
}

function Navigation() {
  const [open, setOpen] = useState(false);
  const toggle = useRef(null);
  return <header className="shell nav-wrap" onKeyDown={event => {
    if (event.key === 'Escape' && open) {
      setOpen(false);
      toggle.current.focus();
    }
  }}>
    <div className="nav-bar">
      <Brand />
      <nav className="navigation" id="navigation" aria-label={copy.menu}>
        {navSections.map((id, index) => <a key={id} href={`#${id}`} onClick={() => setOpen(false)}>{copy.nav[index]}</a>)}
      </nav>
      <div className="nav-actions">
        <div className="languages" aria-label="Language">
          <a href="/" lang="ru" aria-current={language === 'ru' ? 'page' : undefined}>RU</a>
          <a href="/uz/" lang="uz" aria-current={language === 'uz' ? 'page' : undefined}>UZ</a>
        </div>
        <DemoLink small />
        <Button ref={toggle} type="text" className="menu-toggle" aria-label={copy.menu} aria-expanded={open} aria-controls="navigation"
          onClick={() => setOpen(value => !value)}><span /><span /></Button>
      </div>
    </div>
  </header>;
}

function DashboardPreview() {
  const bars = [28, 42, 36, 65, 53, 74, 63, 92, 76, 85, 62, 73];
  const metrics = [[copy.sales, '4 286 500'], [copy.checks, '148'], [copy.average, '28 963']];
  return <figure className="preview">
    <figcaption className="preview-label"><span />{copy.preview}</figcaption>
    <div className="dashboard">
      <div className="dash-top"><i className="mark" aria-hidden="true" /><b>SimplPOS</b><span className="avatar">S</span></div>
      <div className="dash-main">
        <header><h2>{copy.dashboard}</h2><span>{copy.today}</span></header>
        <div className="metrics">
          {metrics.map(([label, value]) => <div key={label}><span>{label}</span><strong>{value}</strong></div>)}
        </div>
        <div className="chart">
          <b>{copy.chart}</b>
          <div className="bars" aria-hidden="true">{bars.map(height => <i key={height} style={{ '--bar': `${height}%` }} />)}</div>
          <div className="times" aria-hidden="true">{['09:00', '12:00', '15:00', '18:00'].map(time => <span key={time}>{time}</span>)}</div>
        </div>
        <div className="dash-activity"><b>{copy.activity}</b><div><span>{copy.rows[0]}</span><strong>+74 500</strong></div></div>
      </div>
    </div>
    <div className="receipt" aria-hidden="true"><small>{copy.rows[2]}</small><strong>+120 000</strong><i>✓</i></div>
  </figure>;
}

function Hero() {
  return <section className="shell hero">
    <div className="hero-copy">
      <Eyebrow>{copy.region}</Eyebrow>
      <h1>{copy.hero[0]}<br /><span>{copy.hero[1]}</span></h1>
      <p className="intro">{copy.intro}</p>
      <DemoLink />
      <p className="proof">{copy.proof}</p>
    </div>
    <DashboardPreview />
  </section>;
}

function Features() {
  const items = copy.features.map(([label, title, description, checks, sample]) => ({
    key: label,
    label,
    children: <article className="feature-panel">
      <div><h3>{title}</h3><p>{description}</p><Checks items={checks} /></div>
      <div className="feature-visual">
        <div className="sample">
          <header><strong>{sample[0]}</strong><small>{copy.example}</small></header>
          {sample.slice(1, 4).map(row => <div key={row} className="sample-row"><span>{row}</span><i /></div>)}
          <div className="sample-total"><span>{sample[4]}</span><strong>{sample[5]}</strong></div>
        </div>
      </div>
    </article>,
  }));
  return <section className="shell section" id="features">
    <Eyebrow>{copy.nav[0]}</Eyebrow>
    <h2 id="features-title">{copy.feature_title}</h2>
    <Tabs className="feature-tabs" type="card" animated={false} items={items} />
  </section>;
}

function Manifesto() {
  const line = useRef(null);
  useEffect(() => {
    if (!('IntersectionObserver' in window) || window.matchMedia('(prefers-reduced-motion: reduce)').matches) return;
    const paragraph = line.current;
    paragraph.classList.add('reveal-ready');
    const observer = new IntersectionObserver(([entry]) => {
      if (entry.isIntersecting) {
        paragraph.classList.add('revealed');
        observer.disconnect();
      }
    }, { threshold: 0.35 });
    observer.observe(paragraph);
    return () => observer.disconnect();
  }, []);
  return <section className="manifesto"><p className="shell" ref={line}>
    {copy.tagline.split(' ').map((word, index) => <React.Fragment key={index}>
      <span style={{ '--delay': `${index * 38}ms` }}>{word}</span>{' '}
    </React.Fragment>)}
  </p></section>;
}

function Setup() {
  return <section className="shell section setup" id="setup">
    <div>
      <Eyebrow>{copy.start}</Eyebrow>
      <h2>{copy.start_title}</h2>
      <ol className="steps">
        {copy.steps.map(([title, description], index) => <li key={title}>
          <span aria-hidden="true">{index + 1}</span><div><h3>{title}</h3><p>{description}</p></div>
        </li>)}
      </ol>
    </div>
    <img src="/social.jpg" alt={copy.photo_alt} width="1100" height="825" loading="lazy" />
  </section>;
}

function Pricing() {
  const [annual, setAnnual] = useState(false);
  const currency = language === 'ru' ? 'сум' : 'so‘m';
  return <section className="pricing section" id="pricing">
    <div className="shell">
      <Eyebrow>{copy.pricing}</Eyebrow>
      <h2>{copy.price_title}</h2>
      <div className="pricing-grid">
        <article className="plan">
          <Segmented
            className="switch"
            aria-label={copy.pricing}
            value={annual ? 'year' : 'month'}
            options={[{ label: copy.monthly, value: 'month' }, { label: copy.yearly, value: 'year' }]}
            onChange={value => setAnnual(value === 'year')}
          />
          <p className="price" aria-live="polite"><strong>{annual ? '2 739 000' : '249 000'}</strong>{' '}
            <span>{annual ? copy.period_year : copy.period_month}</span>
          </p>
          <p className="price-note">{copy.price_note}</p>
          <Checks items={copy.plan} />
          <DemoLink />
        </article>
        <aside className="pricing-extras">
          <article><h3>{copy.setup}</h3><strong>490 000 {currency}</strong><p>{copy.setup_desc}</p></article>
          <article><h3>{copy.extra}</h3><strong>79 000 {copy.period_month}</strong><p>{copy.extra_desc}</p></article>
          <p>{copy.extras}</p>
        </aside>
      </div>
    </div>
  </section>;
}

function FAQ() {
  return <section className="shell section faq" id="faq">
    <div><Eyebrow>{copy.nav[3]}</Eyebrow><h2>{copy.faq_intro}</h2></div>
    <Collapse
      className="faq-questions"
      ghost
      expandIconPosition="end"
      items={copy.faq.map(([question, answer]) => ({ key: question, label: question, children: <p>{answer}</p> }))}
    />
  </section>;
}

function DemoForm() {
  const [state, setState] = useState('ready');
  const [form] = Form.useForm();
  const busy = useRef(false);
  async function submit({ name, phone, store, consent }) {
    if (busy.current) return;
    busy.current = true;
    setState('sending');
    try {
      const response = await fetch(`${apiOrigin}/api/v1/demo-requests/`, {
        method: 'POST',
        credentials: 'omit',
        headers: { 'Content-Type': 'application/json' },
        body: JSON.stringify({
          name,
          phone,
          store: store || '',
          consent,
          language,
        }),
      });
      if (response.status === 201) {
        form.resetFields();
        setState('sent');
      } else {
        setState({ 400: 'error', 429: 'limited' }[response.status] || 'unavailable');
      }
    } catch {
      setState('unavailable');
    } finally {
      busy.current = false;
    }
  }

  return <section className="shell section" id="demo">
    <div className="demo">
      <div><h2>{copy.final_title}</h2><p>{copy.final_desc}</p></div>
      <Form form={form} layout="vertical" onFinish={submit} disabled={state === 'sending'} aria-busy={state === 'sending'}>
        {state === 'sent' && <div role="status"><Alert type="success" message={copy.sent} showIcon /></div>}
        {['error', 'unavailable', 'limited'].includes(state) && <Alert type="error" message={copy[state]} showIcon />}
        <Form.Item name="name" label={copy.name} rules={[{ required: true, whitespace: true, message: copy.nameRequired }]}>
          <Input autoComplete="name" maxLength={100} />
        </Form.Item>
        <Form.Item name="phone" label={copy.phone} rules={[{
          required: true,
          transform: value => (value || '').replace(/[\s()\-]/g, ''),
          pattern: /^\+?998[0-9]{9}$/,
          message: copy.phoneInvalid,
        }]}>
          <Input type="tel" autoComplete="tel" maxLength={32} placeholder="+998 90 123 45 67" />
        </Form.Item>
        <Form.Item name="store" label={copy.store}>
          <Input autoComplete="organization" maxLength={120} />
        </Form.Item>
        <Form.Item name="consent" valuePropName="checked" rules={[{ validator: (_, checked) => (
          checked ? Promise.resolve() : Promise.reject(new Error(copy.consentRequired))
        ) }]}>
          <Checkbox>{copy.consent}</Checkbox>
        </Form.Item>
        <Button htmlType="submit" type="primary" size="large" loading={state === 'sending'}>
          {state === 'sending' ? copy.sending : copy.submit} <span aria-hidden="true">↗</span>
        </Button>
      </Form>
    </div>
  </section>;
}

function App() {
  return <>
    <a className="skip" href="#main">{copy.skip}</a>
    <Navigation />
    <main id="main"><Hero /><Features /><Manifesto /><Setup /><Pricing /><FAQ /><DemoForm /></main>
    <footer className="shell footer">
      <Brand href="#main" />
      <details><summary>{copy.privacy}</summary><p>{copy.privacy_text}</p></details>
    </footer>
  </>;
}

const theme = {
  token: {
    colorPrimary: '#bc3d1e',
    colorText: '#221a15',
    colorTextSecondary: '#675a50',
    colorBorder: '#bbad9f',
    colorBgContainer: '#fffdf8',
    borderRadius: 8,
    controlHeight: 44,
    controlHeightLG: 48,
    fontFamily: 'Manrope, system-ui, sans-serif',
  },
  components: {
    Button: { fontWeight: 650, primaryShadow: 'none' },
    Tabs: {
      cardBg: '#f2e9dc',
      colorBgContainer: '#fffdf8',
      colorBorderSecondary: '#e8ded1',
      itemSelectedColor: '#8b2d17',
    },
    Segmented: { trackBg: '#f2e9dc', itemSelectedBg: '#fffdf8', itemSelectedColor: '#8b2d17' },
  },
};

createRoot(document.getElementById('root')).render(<ConfigProvider theme={theme}><App /></ConfigProvider>);
