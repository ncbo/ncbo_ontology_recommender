require_relative 'specialization_result'

module OntologyRecommender

  module Evaluators
    ##
    # Ontology specialization evaluator
    class SpecializationEvaluator

      attr_reader :pref_score, :syn_score, :multiterm_score

      def initialize(pref_score, syn_score, multiterm_score)
        @logger = Kernel.const_defined?('LOGGER') ? Kernel.const_get('LOGGER') : Logger.new(STDOUT)
        @pref_score = pref_score
        @syn_score = syn_score
        @multiterm_score = multiterm_score
        @spec_scores_hash = nil
        @metrics_hash = nil
      end

      def evaluate(annotations_hash, ont_acronym)
        if @spec_scores_hash.nil?
          @spec_scores_hash = {}
          top_spec_score = 0

          annotations_hash.each do |acr, anns|
            # Calculates the specialization score
            spec_score = 0
            # Number of classes in the ontology
            num_classes = get_number_of_classes(acr)

            if num_classes.nil? || num_classes == 0
              @logger.debug("Number of classes for #{acr} is #{num_classes}. Specialization score set to 0.")
            else
              # For ALL the annotations done with the ontology...
              # anns.each { |ann| spec_score += get_annotation_score(ann) + (2 * ann.hierarchySize) }
              # removing hierarchySize from the calculation for now. There is a bug that returns hierarchySize as 0 for some annotations
              # Ex: neocortex in MA ontology
              # Disabled in 57be7c1 (ncbo/ncbo_ontology_recommender#2) because of ncbo/ncbo_annotator#3, still open:
              # MA's neocortex should report 12 but reports 0. Deliberately not a config toggle while that bug stands,
              # since it would score known-bad data. Re-enabling it later needs:
              #   - ncbo/ncbo_annotator#3 fixed first;
              #   - annotator_hierarchy_levels > 0 (config.rb), or hierarchySize is always 0 and the term does nothing;
              #   - a re-check of recommendation quality, since it changes rankings.
              # The original weight was 2.
              anns.each { |ann| spec_score += get_annotation_score(ann) }

              # Normalization by ontology size
              divisor = Math.log10(num_classes)

              if divisor > 0
                spec_score = (spec_score / divisor).round(3)
              else
                spec_score = 0
              end
            end

            if spec_score > top_spec_score
              top_spec_score = spec_score
            end
            # The normalized score (range [0,1]) will be computed and assigned after evaluating all ontologies
            @spec_scores_hash[acr] = OntologyRecommender::Evaluators::SpecializationResult.new(spec_score.round(3), nil)
          end

          @spec_scores_hash.each do |acr, spec_result|
            spec_result.normalizedScore = OntologyRecommender::Helpers.normalize(spec_result.score, 0, top_spec_score, 0, 1).round(3)
            @spec_scores_hash[acr] = spec_result
          end
        end

        @spec_scores_hash[ont_acronym] || OntologyRecommender::Evaluators::SpecializationResult.new(0, 0)
      end

      private

      # The annotation score is computed in the same way than for the coverage evaluation
      def get_annotation_score(annotation)
        number_of_words = annotation.text.split(" ").length
        match_type_score = annotation.matchType == 'PREF' ? @pref_score : @syn_score
        if number_of_words == 1
          score = match_type_score
        else
          score = (match_type_score + @multiterm_score) * number_of_words
        end
        score
      end

      def get_number_of_classes(ont_acronym)
        @metrics_hash ||= self.class.class_counts(@logger)

        cls_count = @metrics_hash[ont_acronym]
        # if cls_count is not found, nil is returned
        cls_count = nil if cls_count && cls_count < 0
        cls_count
      end

      @class_counts_lock = Mutex.new
      @class_counts_cache = nil

      # A load where some submissions failed is retried after this many seconds instead of the full TTL
      PARTIAL_CLASS_COUNTS_TTL = 60

      # Class counts for the latest parsed submission of every ontology, as a Hash |acronym, count|.
      # Loading them means reading every RDF submission from the triplestore, so the result is
      # cached per process for OntologyRecommender.settings.class_count_cache_ttl seconds.
      def self.class_counts(logger)
        ttl = (OntologyRecommender.settings.class_count_cache_ttl || 0).to_i
        return load_class_counts(logger).first if ttl <= 0

        @class_counts_lock.synchronize do
          now = Process.clock_gettime(Process::CLOCK_MONOTONIC)
          if @class_counts_cache.nil? || now >= @class_counts_cache[:expires_at]
            counts, complete = load_class_counts(logger)
            ttl = [ttl, PARTIAL_CLASS_COUNTS_TTL].min unless complete
            @class_counts_cache = { counts: counts.freeze, expires_at: now + ttl }
          end
          @class_counts_cache[:counts]
        end
      end

      def self.clear_class_counts_cache
        @class_counts_lock.synchronize { @class_counts_cache = nil }
      end

      # Returns [counts, complete], where complete is false if any submission's count failed to load
      def self.load_class_counts(logger)
        counts = {}
        complete = true
        retrieve_latest_submissions.each do |acronym, sub|
          begin
            counts[acronym] = sub.class_count(logger)
          rescue StandardError => e
            complete = false
            logger.error(e.message + "\n" + e.backtrace.join("\n\t"))
          end
        end
        [counts, complete]
      end

      def self.retrieve_latest_submissions(options={})
        # Only the attributes needed to pick the latest submission and compute its class count
        includes = [:submissionId, :hasOntologyLanguage, { ontology: [:acronym], metrics: [:classes, :individuals] }]
        submissions_query = LinkedData::Models::OntologySubmission.where(submissionStatus: [code: "RDF"])
        include_views = options[:also_include_views] || false
        submissions_query = submissions_query.filter(Goo::Filter.new(ontology: [:viewOf]).unbound) unless include_views
        submissions = submissions_query.include(includes).to_a
        # Figure out latest parsed submissions using all submissions
        latest_submissions = {}

        submissions.each do |sub|
          latest_submissions[sub.ontology.acronym] ||= sub
          latest_submissions[sub.ontology.acronym] = sub if sub.submissionId > latest_submissions[sub.ontology.acronym].submissionId
        end
        latest_submissions
      end

    end
  end
end