SELECT FORMAT('L%02d', lap) AS Lap, driver AS Driver, pos AS Pos,
  stint AS Stint, lap_s AS Pace, gap_s AS Gap, ahead_s AS Ahead,
  s1 AS S1, s2 AS S2, s3 AS S3, speed_kmh AS Trap,
  track_c AS Track, air_c AS Air, weather AS Weather,
  pit AS Pit, pit_s AS StopTime, podium_pct AS Podium
FROM `chernobyl-animal-farm.gold.rpt_silverstone_telemetry`
