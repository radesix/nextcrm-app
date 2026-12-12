import React from "react";

/**
 * Footer for the signed-out pages (sign-in, pending, inactive). Unlike the in-app
 * Footer it shows no CRM or Next.js version: those pages are public, and an exact
 * release number lets anyone look up its known vulnerabilities.
 */
const AuthFooter = () => (
  <footer className="flex flex-row h-8 justify-end items-center w-full text-xs text-muted-foreground p-5">
    {process.env.NEXT_PUBLIC_APP_NAME}
  </footer>
);

export default AuthFooter;
