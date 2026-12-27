module RadiantForum
  # Signing out leaves a cookie that tells the forum's script to forget the
  # drafts in the browser, as the page signed out from may not have had it.
  module ForgetDrafts
    def destroy
      cookies[:forum_signed_out] = { value: "1", expires: 1.year, same_site: :lax }
      super
    end
  end
end
