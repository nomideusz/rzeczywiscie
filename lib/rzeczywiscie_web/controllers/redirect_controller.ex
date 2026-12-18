defmodule RzeczywiscieWeb.RedirectController do
  use RzeczywiscieWeb, :controller

  @doc """
  Kruk is one app, Properties: the root path sends visitors to the listings.
  """
  def properties(conn, _params) do
    redirect(conn, to: ~p"/real-estate")
  end

  def deals(conn, _params), do: redirect(conn, to: ~p"/deals")
  def ai_deals(conn, _params), do: redirect(conn, to: ~p"/deals?view=ai")
end
