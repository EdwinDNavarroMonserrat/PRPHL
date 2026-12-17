# ============================================================
# Author: Edwin Daniel Navarro Monserrat
# Description: HAI/AR bioinformatics workflow
# Primarily useful for genomic outbreak investigation
# Parses outputs from PHoeNIx, CorGE+, and PoODLE
# ============================================================


# ============================================================
# Packages
# ============================================================

library(tidyverse)
library(ape)
library(ggtree)
library(janitor)
library(fs)
library(kableExtra) #used in the quarto document that sources this script
library(plotly)


# ============================================================
# Configuration
# ============================================================

organism <- "Enterobacter_hormaechei"

phoenix_dir <- "/home/edwin/Analisis_bioinformaticos/HAI_AR_CPO"


# Genes highlighted by GRiPHin:
# Big 5 carbapenemases + acquired blaOXA genes

priority_carbapenemases <- c(
  "blaIMP-18",
  "blaIMP-27",
  "blaKPC-2",
  "blaKPC-3",
  "blaKPC-45",
  "blaKPC-4",
  "blaKPC-5",
  "blaKPC-6",
  "blaNDM-1",
  "blaNDM-5",
  "blaOXA-181",
  "blaOXA-23",
  "blaOXA-72",
  "blaVIM-2"
)


# ============================================================
# File discovery
# ============================================================

find_phoenix_file <- function(path, pattern) {
  
  files <- dir_ls(
    path,
    recurse = TRUE,
    type = "file",
    regexp = pattern
  )
  
  if (length(files) == 0) {
    stop(
      "No PHoeNIx file found matching: ",
      pattern
    )
  }
  
  if (length(files) > 1) {
    stop(
      "Multiple PHoeNIx files found matching: ",
      pattern,
      "\n",
      paste(files, collapse = "\n")
    )
  }
  
  files
}


# ------------------------------------------------------------
# Locate PHoeNIx files
# ------------------------------------------------------------

griphin_file <- fs::path(
  phoenix_dir,
  "griphin_master.tsv"
)

phoenix_summary_file <- fs::path(
  phoenix_dir,
  "phoenix_master.tsv"
)

# Validate master files
if (!fs::file_exists(griphin_file)) {
  stop("GRiPHin master file not found: ", griphin_file)
}

if (!fs::file_exists(phoenix_summary_file)) {
  stop("PHoeNIx master file not found: ", phoenix_summary_file)
}


# ============================================================
# GRiPHin isolate information
# ============================================================

parse_griphin <- function(file) {
  
  read_tsv(
    file,
    show_col_types = FALSE
  ) |>
    clean_names() |>
    transmute(
      sample = wgs_id,
      qc = minimum_qc_check,
      organism = final_taxa_id,
      mlst = primary_mlst
    )
}


# ------------------------------------------------------------
# Parse GRiPHin
# ------------------------------------------------------------

phoenix_isolates <- parse_griphin(
  griphin_file
)


# ============================================================
# PHoeNIx AMR summary
# ============================================================

parse_phoenix_amr_raw <- function(file) {
  
  read_tsv(
    file,
    show_col_types = FALSE
  ) |>
    clean_names() |>
    transmute(
      sample = wgs_id,
      beta_lactam_genes =
        gamma_beta_lactam_resistance_genes,
      other_amr_genes =
        gamma_other_ar_genes
    )
}


# ------------------------------------------------------------
# Parse raw AMR information
# ------------------------------------------------------------

phoenix_amr_raw <- parse_phoenix_amr_raw(
  phoenix_summary_file
)


# ============================================================
# Normalize AMR genes
# ============================================================

parse_amr_genes <- function(amr_raw) {
  
  amr_raw |>
    pivot_longer(
      cols = c(
        beta_lactam_genes,
        other_amr_genes
      ),
      names_to = "amr_group",
      values_to = "raw_annotation"
    ) |>
    mutate(
      amr_group = recode(
        amr_group,
        beta_lactam_genes = "beta_lactam",
        other_amr_genes = "other_amr"
      )
    ) |>
    separate_longer_delim(
      raw_annotation,
      delim = ","
    ) |>
    mutate(
      raw_annotation = str_trim(
        raw_annotation
      )
    ) |>
    filter(
      !is.na(raw_annotation),
      raw_annotation != ""
    )
}


# ------------------------------------------------------------
# Parse AMR genes into long format
# ------------------------------------------------------------

phoenix_amr <- parse_amr_genes(
  phoenix_amr_raw
)


# ============================================================
# Flag priority carbapenemases
# ============================================================

flag_priority_carbapenemases <- function(
    amr,
    priority_genes
) {
  
  pattern <- str_c(
    priority_genes,
    collapse = "|"
  )
  
  amr |>
    mutate(
      priority_gene = str_extract(
        raw_annotation,
        pattern
      ),
      priority_carbapenemase =
        !is.na(priority_gene)
    )
}


# ------------------------------------------------------------
# Apply priority carbapenemase flag
# ------------------------------------------------------------

phoenix_amr <- phoenix_amr |>
  flag_priority_carbapenemases(
    priority_carbapenemases
  )


# ============================================================
# Priority carbapenemase results
# ============================================================

# Long-format table containing only priority genes

phoenix_priority_amr <- phoenix_amr |>
  filter(
    priority_carbapenemase
  ) |>
  select(
    sample,
    priority_gene,
    raw_annotation
  )


# ------------------------------------------------------------
# Collapse priority genes to one row per isolate
# ------------------------------------------------------------

phoenix_priority_by_sample <- phoenix_priority_amr |>
  group_by(
    sample
  ) |>
  summarise(
    priority_carbapenemases = str_c(
      sort(
        unique(priority_gene)
      ),
      collapse = ", "
    ),
    .groups = "drop"
  )


# ============================================================
# PHoeNIx output objects
# ============================================================

# phoenix_isolates
#   One row per isolate:
#   sample | qc | organism | mlst
#
# phoenix_amr_raw
#   Original GAMMA AMR fields from Phoenix_Summary.tsv
#
# phoenix_amr
#   Long-format AMR results:
#   sample | amr_group | raw_annotation |
#   priority_gene | priority_carbapenemase
#
# phoenix_priority_amr
#   Long-format priority carbapenemase results
#
# phoenix_priority_by_sample
#   Priority carbapenemases collapsed to one row per isolate

# ============================================================
# CorGE+ Configuration
# ============================================================

corge_dir <- "/home/edwin/Analisis_bioinformaticos/HAI_AR_CPO/HAI_corge"

corge_organism_dir <- path(
  corge_dir,
  organism
)


# ============================================================
# CorGE+ Directory Validation
# ============================================================

if (!dir_exists(corge_organism_dir)) {
  stop(
    "CorGE+ organism directory does not exist: ",
    corge_organism_dir
  )
}


# ============================================================
# CorGE+ File Discovery
# ============================================================

find_corge_file <- function(path, pattern) {
  
  files <- dir_ls(
    path,
    recurse = TRUE,
    type = "file",
    regexp = pattern
  )
  
  if (length(files) == 0) {
    stop(
      "No CorGE+ file found matching: ",
      pattern,
      "\nDirectory: ",
      path
    )
  }
  
  if (length(files) > 1) {
    stop(
      "Multiple CorGE+ files found matching: ",
      pattern,
      "\n",
      paste(files, collapse = "\n")
    )
  }
  
  files
}


# ============================================================
# Locate CorGE+ Files
# ============================================================

# Potential genomic linkages

corge_linkages_file <- find_corge_file(
  path(corge_organism_dir, "linkages"),
  "potential_linkages\\.csv$"
)


# HC15 genomic context groups

corge_hc15_file <- find_corge_file(
  path(corge_organism_dir, "genomic_context_groups"),
  "_HC15\\.csv$"
)


# HC20 genomic context groups

corge_hc20_file <- find_corge_file(
  path(corge_organism_dir, "genomic_context_groups"),
  "_HC20\\.csv$"
)


# Organism-specific metadata

corge_metadata_file <- find_corge_file(
  path(corge_organism_dir, "metadata"),
  "\\.tsv$"
)


# ReporTree cgMLST Hamming distance matrix

corge_hamming_file <- find_corge_file(
  path(corge_organism_dir, "ReporTree"),
  "_dist_hamming\\.tsv$"
)


# ReporTree Newick tree

corge_tree_file <- find_corge_file(
  path(corge_organism_dir, "ReporTree"),
  "_single_HC\\.nwk$"
)


# ============================================================
# CorGE+ Potential Linkages
# ============================================================

parse_corge_linkages <- function(file) {
  
  read_csv(
    file,
    show_col_types = FALSE
  ) |>
    clean_names() |>
    select(
      sample,
      species,
      data_type,
      analysis_length,
      percentage_called,
      completeness_qc,
      min_dist,
      strong_linkages,
      intermediate_linkages
    )
}


# ------------------------------------------------------------
# Parse potential linkages
# ------------------------------------------------------------

corge_linkages_all <- parse_corge_linkages(
  corge_linkages_file
)


# ------------------------------------------------------------
# Separate passing and failing completeness QC
# ------------------------------------------------------------

corge_linkages <- corge_linkages_all |>
  filter(
    is.na(completeness_qc) |
      completeness_qc != "FAIL"
  )


corge_qc_failures <- corge_linkages_all |>
  filter(
    completeness_qc == "FAIL"
  )


# ============================================================
# CorGE+ Genomic Context Groups
# ============================================================

parse_corge_context_group <- function(file) {
  
  read_csv(
    file,
    show_col_types = FALSE
  ) |>
    clean_names()
}


# ------------------------------------------------------------
# Parse HC15
# ------------------------------------------------------------

corge_hc15 <- parse_corge_context_group(
  corge_hc15_file
)


# ------------------------------------------------------------
# Parse HC20
# ------------------------------------------------------------

corge_hc20 <- parse_corge_context_group(
  corge_hc20_file
)


# ============================================================
# CorGE+ Organism Metadata
# ============================================================

parse_corge_metadata <- function(file) {
  
  read_tsv(
    file,
    show_col_types = FALSE
  ) |>
    clean_names()
}


# ------------------------------------------------------------
# Parse organism-specific metadata
# ------------------------------------------------------------

corge_metadata <- parse_corge_metadata(
  corge_metadata_file
)


# ============================================================
# ReporTree cgMLST Hamming Distance Matrix
# ============================================================

parse_corge_hamming <- function(file) {
  
  read_tsv(
    file,
    show_col_types = FALSE,
    name_repair = "minimal"
  )
}


# ------------------------------------------------------------
# Parse cgMLST Hamming distance matrix
# ------------------------------------------------------------

corge_hamming <- parse_corge_hamming(
  corge_hamming_file
)


# ============================================================
# ReporTree Tree
# ============================================================

parse_corge_tree <- function(file) {
  
  tree <- ape::read.tree(
    file = file
  )
  
  if (is.null(tree)) {
    stop(
      "Unable to read CorGE+ ReporTree tree: ",
      file
    )
  }
  
  tree
}


# ------------------------------------------------------------
# Parse ReporTree tree
# ------------------------------------------------------------

corge_tree <- parse_corge_tree(
  corge_tree_file
)


# ============================================================
# CorGE+ Output Objects
# ============================================================

# corge_linkages_all
#   All isolates from potential_linkages.csv
#
# corge_linkages
#   Isolates excluding completeness_qc == "FAIL"
#
# corge_qc_failures
#   Isolates with completeness_qc == "FAIL"
#
# corge_hc15
#   HC15 genomic context groups
#
# corge_hc20
#   HC20 genomic context groups
#
# corge_metadata
#   Organism-specific metadata used/generated by CorGE+
#
# corge_hamming
#   ReporTree pairwise cgMLST Hamming distance matrix
#
# corge_tree
#   ReporTree Newick tree parsed as an ape "phylo" object
#
# corge_tree_file
#   Original path to the ReporTree Newick tree


# ============================================================
# PoODLE Configuration
# ============================================================

poodle_dir <- "/home/edwin/Analisis_bioinformaticos/HAI_AR_CPO/HAI_poodle"

poodle_organism_dir <- path(
  poodle_dir,
  organism
)


# ============================================================
# PoODLE Directory Validation
# ============================================================

if (!dir_exists(poodle_organism_dir)) {
  stop(
    "PoODLE organism directory does not exist: ",
    poodle_organism_dir
  )
}


# ============================================================
# Discover PoODLE Cluster Directories
# ============================================================

poodle_cluster_dirs <- dir_ls(
  poodle_organism_dir,
  type = "directory",
  recurse = FALSE
)


if (length(poodle_cluster_dirs) == 0) {
  stop(
    "No PoODLE cluster directories found in: ",
    poodle_organism_dir
  )
}


# ------------------------------------------------------------
# Create cluster index
# ------------------------------------------------------------

poodle_clusters <- tibble(
  cluster = path_file(
    poodle_cluster_dirs
  ),
  cluster_dir = as.character(
    poodle_cluster_dirs
  )
)


# ============================================================
# PoODLE File Discovery
# ============================================================
find_poodle_file <- function(path, pattern) {
  
  # Some clusters may not produce Gubbins outputs.
  # Treat missing directories as unavailable results.
  if (!fs::dir_exists(path)) {
    return(NA_character_)
  }
  
  files <- fs::dir_ls(
    path,
    recurse = TRUE,
    type = "file",
    regexp = pattern
  )
  
  if (length(files) == 0) {
    return(NA_character_)
  }
  
  if (length(files) > 1) {
    stop(
      "Multiple PoODLE files found matching: ",
      pattern,
      "\nDirectory: ",
      path,
      "\n",
      paste(files, collapse = "\n")
    )
  }
  
  as.character(files)
}


# ============================================================
# Discover Cluster Files
# ============================================================

poodle_files <- poodle_clusters |>
  mutate(
    
    # --------------------------------------------------------
    # Gubbins linkage results
    # --------------------------------------------------------
    
    gubbins_linkages_file = map_chr(
      cluster_dir,
      ~ find_poodle_file(
        .x,
        "linkages_gubbins\\.csv$"
      )
    ),
    
    # --------------------------------------------------------
    # Snippy linkage results
    # --------------------------------------------------------
    
    snippy_linkages_file = map_chr(
      cluster_dir,
      ~ find_poodle_file(
        .x,
        "linkages_snippy\\.csv$"
      )
    ),
    
    # --------------------------------------------------------
    # Gubbins final phylogenetic tree
    #
    # Explicitly selects:
    # <organism>_<cluster>.final_tree.tre
    #
    # and avoids:
    # <organism>_<cluster>.node_labelled.final_tree.tre
    # --------------------------------------------------------
    
    gubbins_tree_file = map2_chr(
      cluster_dir,
      cluster,
      ~ find_poodle_file(
        path(
          .x,
          "gubbins"
        ),
        str_c(
          organism,
          "_",
          .y,
          "\\.final_tree\\.tre$"
        )
      )
    ),
    
    # --------------------------------------------------------
    # Gubbins recombination-filtered SNP distance matrix
    #
    # Expected filename:
    # <organism>_<cluster>_gubbins_dist.tsv
    # --------------------------------------------------------
    
    gubbins_dist_file = map2_chr(
      cluster_dir,
      cluster,
      ~ find_poodle_file(
        path(
          .x,
          "gubbins"
        ),
        str_c(
          organism,
          "_",
          .y,
          "_gubbins_dist\\.tsv$"
        )
      )
    )
  )


# ============================================================
# Parse PoODLE Linkages
# ============================================================

parse_poodle_linkages <- function(
    file,
    cluster,
    method
) {
  
  if (is.na(file)) {
    return(tibble())
  }
  
  read_csv(
    file,
    show_col_types = FALSE
  ) |>
    clean_names() |>
    mutate(
      cluster = cluster,
      method = method,
      .before = 1
    )
}


# ============================================================
# Parse Gubbins Linkages
# ============================================================

poodle_gubbins_linkages <- pmap(
  list(
    poodle_files$gubbins_linkages_file,
    poodle_files$cluster
  ),
  \(file, cluster) {
    
    parse_poodle_linkages(
      file = file,
      cluster = cluster,
      method = "gubbins"
    )
  }
) |>
  list_rbind()


# ============================================================
# Parse Snippy Linkages
# ============================================================

poodle_snippy_linkages <- pmap(
  list(
    poodle_files$snippy_linkages_file,
    poodle_files$cluster
  ),
  \(file, cluster) {
    
    parse_poodle_linkages(
      file = file,
      cluster = cluster,
      method = "snippy"
    )
  }
) |>
  list_rbind()


# ============================================================
# Combined PoODLE Linkages
# ============================================================

poodle_linkages <- bind_rows(
  poodle_gubbins_linkages,
  poodle_snippy_linkages
)


# ============================================================
# Parse Gubbins SNP Distance Matrices
# ============================================================

parse_poodle_gubbins_dist <- function(file) {
  
  if (is.na(file)) {
    return(NULL)
  }
  
  read_tsv(
    file,
    show_col_types = FALSE,
    name_repair = "minimal"
  )
}


# ------------------------------------------------------------
# Read each cluster Gubbins SNP distance matrix
# ------------------------------------------------------------

poodle_gubbins_distances <- poodle_files |>
  filter(
    !is.na(gubbins_dist_file)
  ) |>
  transmute(
    cluster,
    method = "gubbins",
    dist_file = gubbins_dist_file,
    distance_matrix = map(
      gubbins_dist_file,
      parse_poodle_gubbins_dist
    )
  )


# ============================================================
# Parse Gubbins Trees
# ============================================================

parse_poodle_tree <- function(file) {
  
  if (is.na(file)) {
    return(NULL)
  }
  
  tree <- ape::read.tree(
    file = file
  )
  
  if (is.null(tree)) {
    stop(
      "Unable to read PoODLE tree: ",
      file
    )
  }
  
  tree
}


# ------------------------------------------------------------
# Read each cluster tree
# ------------------------------------------------------------

poodle_trees <- poodle_files |>
  filter(
    !is.na(gubbins_tree_file)
  ) |>
  transmute(
    cluster,
    method = "gubbins",
    tree_file = gubbins_tree_file,
    tree = map(
      gubbins_tree_file,
      parse_poodle_tree
    )
  )


# ============================================================
# PoODLE Output Objects
# ============================================================

# poodle_clusters
#   Index of all discovered PoODLE cluster directories
#
# poodle_files
#   One row per cluster containing paths to:
#     Gubbins linkage file
#     Snippy linkage file
#     Gubbins final tree
#     Gubbins SNP distance matrix
#
# poodle_gubbins_linkages
#   Gubbins recombination-filtered linkage results
#   from all discovered clusters
#
# poodle_snippy_linkages
#   Snippy core-SNP linkage results
#   from all discovered clusters
#
# poodle_linkages
#   Combined Gubbins + Snippy linkage results
#   distinguished by the "method" column
#
# poodle_gubbins_distances
#   One row per PoODLE cluster containing:
#     cluster
#     method
#     dist_file
#     distance_matrix
#   where distance_matrix is the recombination-filtered
#   Gubbins SNP distance matrix
#
# poodle_trees
#   One row per cluster containing:
#     cluster
#     method
#     tree_file
#     tree (ape phylo object)