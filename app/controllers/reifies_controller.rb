class ReifiesController < ApplicationController
  def create
    version = PaperTrail::Version.find(params[:version_id])
    item = version.reify
    keep_current_times_and_supersession(item)
    if authorize(item) && item.save
      redirect_to item, notice: "Successfully reified"
    else
      redirect_to root_path, alert: "Could not reify version"
    end
  end

  private

  # Restoring a version of an entry puts back its text, not its times: times
  # change only together with the clip cut for them (the entry's edit, or a
  # retime and its undo on the review page), so a restored version never pairs
  # old times with the current clip. Nor whether it is superseded: that is
  # decided, and undone, on the review page. A deleted entry comes back whole.
  def keep_current_times_and_supersession(item)
    return unless item.is_a?(DictionaryEntry) && item.persisted?

    item.restore_attributes(%i[region_start region_end superseded_by_id superseded_at])
  end
end
