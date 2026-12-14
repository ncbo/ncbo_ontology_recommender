require 'goo'
require 'ostruct'
require 'set'

module OntologyRecommender
  extend self
  attr_reader :settings

  @settings = OpenStruct.new
  @settings_run = false

  def config(&block)
    return if @settings_run

    # Set defaults
    @settings.input_type ||= 1
    @settings.output_type ||= 1
    @settings.delimiter ||= ','
    # Coverage evaluation
    @settings.wc ||= 0.55
    @settings.pref_score ||= 10
    @settings.syn_score ||= 5
    # According to the annotation score formula, this value ensures that an annotation 'a1' that covers two terms gets
    # a better score than two independent annotations 'a2' and 'a3', even if a1 is SYN and a2 and a3 are PREF
    @settings.multiterm_score ||= 6
    # Specialization evaluation
    @settings.ws ||= 0.15
    # Seconds to cache per-ontology class counts in-process (0 disables caching)
    @settings.class_count_cache_ttl ||= 3600
    # Acceptance evaluation
    @settings.wa ||= 0.15
    @settings.w_bp ||= 0.50
    @settings.w_umls ||= 0.50
    # Detail evaluation
    @settings.wd ||= 0.15
    @settings.top_defs ||= 1
    @settings.top_syns ||= 3
    @settings.top_props ||= 17
    # Other parameters
    # Class hierarchy levels the Annotator expands for each annotation (0 disables expansion).
    # Only feeds the hierarchySize reported per annotation, reported as 0 when disabled. No score uses it:
    # the specialization evaluator dropped it in 2017 (ncbo/ncbo_ontology_recommender#2) because the
    # Annotator reports wrong hierarchy sizes (ncbo/ncbo_annotator#3, still open). Expansion costs one
    # uncached triplestore query per level per request, so deployments that don't need hierarchySize
    # can set this to 0.
    @settings.annotator_hierarchy_levels ||= 5
    @settings.max_elements_set ||= 3
    @settings.max_results_single ||= 25
    @settings.max_results_sets ||= 25

    yield @settings if block_given?
    @settings_run = true
  end

end
