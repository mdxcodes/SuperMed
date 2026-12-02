"use strict";
Object.defineProperty(exports, "__esModule", { value: true });
exports.determinePriority = determinePriority;
exports.requirementsForEmergency = requirementsForEmergency;
function determinePriority(input) {
    const a = input.assessment;
    const reasons = [];
    if (a.conscious === false)
        reasons.push('Unconscious patient');
    if (a.breathingDifficulty)
        reasons.push('Breathing difficulty');
    if (a.severeBleeding)
        reasons.push('Severe bleeding');
    if (input.emergencyType.toLowerCase() === 'cardiac' || a.chestPain)
        reasons.push('Cardiac indicator');
    if (a.trauma)
        reasons.push('Trauma indicator');
    const p1 = a.conscious === false || a.breathingDifficulty || a.severeBleeding;
    const p2 = !p1 && (a.chestPain || a.trauma || input.emergencyType.toLowerCase() === 'cardiac');
    return { priority: p1 ? 'P1' : p2 ? 'P2' : 'P3', reasons };
}
function requirementsForEmergency(input) {
    const type = input.emergencyType.toLowerCase();
    const a = input.assessment;
    const capabilities = new Set();
    const equipment = new Set();
    if (a.conscious === false || a.breathingDifficulty || a.severeBleeding || a.trauma)
        capabilities.add('ALS');
    if (type === 'cardiac' || a.chestPain)
        capabilities.add('CARDIAC');
    if (a.trauma || type === 'accident' || type === 'trauma')
        capabilities.add('TRAUMA');
    if (a.neonatal)
        capabilities.add('NEONATAL');
    if (a.pediatric)
        capabilities.add('PEDIATRIC');
    if (a.breathingDifficulty)
        equipment.add('OXYGEN');
    if (type === 'cardiac' || a.chestPain) {
        equipment.add('DEFIB');
        equipment.add('ECG');
    }
    return { capabilities: [...capabilities], equipment: [...equipment] };
}
