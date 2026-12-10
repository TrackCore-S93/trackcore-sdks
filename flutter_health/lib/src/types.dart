/// The health types this package reads from the phone.
library;

/// How a type is read from the health store and sent.
enum HealthReadKind {
  /// A running total, read as one figure per quarter of an hour.
  total,

  /// A rate, read as one average per quarter of an hour.
  average,

  /// Single readings, sent one by one.
  reading,

  /// Workouts, each with what was done.
  workout,

  /// Nights and naps, each with its stages.
  sleep,
}

/// One kind of health value the phone can hold.
///
/// [code] is the TrackCore type the values are stored as, and what
/// `healthData.records(types: …)` and `healthData.daily(types: …)` take.
enum TrackCoreHealthType {
  /// Steps walked. Stored as `steps`, a whole count.
  steps('steps', HealthReadKind.total),

  /// Heart rate. Stored as `heart_rate`, in beats per minute.
  heartRate('heart_rate', HealthReadKind.average),

  /// Resting heart rate. Stored as `resting_heart_rate`, in beats per minute.
  restingHeartRate('resting_heart_rate', HealthReadKind.reading),

  /// Energy burned by moving. Stored as `active_energy_burned`, in kcal.
  activeEnergyBurned('active_energy_burned', HealthReadKind.total),

  /// Distance walked and run. Stored as `distance_walking_running`, in metres.
  distanceWalkingRunning('distance_walking_running', HealthReadKind.total),

  /// Body weight. Stored as `body_mass`, in kg.
  bodyMass('body_mass', HealthReadKind.reading),

  /// Height. Stored as `height`, in metres.
  height('height', HealthReadKind.reading),

  /// Water drunk. Stored as `water`, in ml.
  water('water', HealthReadKind.total),

  /// Workouts. Stored as `workout`, each a session in minutes.
  workout('workout', HealthReadKind.workout),

  /// Sleep. Stored as `sleep`, each a session in minutes asleep.
  sleep('sleep', HealthReadKind.sleep);

  const TrackCoreHealthType(this.code, this.kind);

  /// The TrackCore type code.
  final String code;

  /// How the type is read and sent.
  final HealthReadKind kind;
}
