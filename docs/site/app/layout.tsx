import { RootProvider } from 'fumadocs-ui/provider/next';
import './global.css';

/** Kept out of PostCSS/Lightning CSS (no ::highlight support yet). */
const searchHighlightCss = [
  '::' + 'highlight(fd-search) {',
  '  color: var(--color-fd-primary-foreground, var(--pd-accent-fg));',
  '  background-color: var(--color-fd-primary, var(--pd-accent));',
  '}',
].join('\n');
export default function Layout({ children }: LayoutProps<'/'>) {
  return (
    <html lang="en" className="font-sans antialiased" suppressHydrationWarning>
      
      <head>
        <style dangerouslySetInnerHTML={{ __html: searchHighlightCss }} />
      </head><body className="flex flex-col min-h-screen">
        <RootProvider>{children}</RootProvider>
      </body>
    </html>
  );
}
